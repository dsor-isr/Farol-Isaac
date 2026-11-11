# Shared helpers for farol.sh and run_dev.sh. Source it, do not execute it.
#
# Environment overrides:
#   FAROL_SIF        SIF image to run (default: /scratch/$USER/farol-isaac/farol-isaac.sif).
#                    Images outside /scratch are copied to this node's /scratch
#                    first, once per node and again only when the source changes.
#   FAROL_PUBLIC_IP  Address advertised to the streaming client (default: this
#                    node's address inside a Slurm job, 100.68.8.71 otherwise)
#   FAROL_TOOLS_DIR  This repo's tools/ folder (set by the entry scripts)

set -Eeuo pipefail
trap 'printf "ERROR at line %s: %s\n" "$LINENO" "$BASH_COMMAND" >&2' ERR

REPO_ROOT="$(cd "${FAROL_TOOLS_DIR:-$(dirname "${BASH_SOURCE[0]}")}/.." && pwd)"
SCRATCH_DIR="/scratch/$(id -un)/farol-isaac"
SIF_SOURCE="${FAROL_SIF:-$SCRATCH_DIR/farol-isaac.sif}"
SIF="$SIF_SOURCE"  # The image actually run; require_sif may point it at a staged copy.

# Inside a Slurm job the simulator runs on whichever node was allocated, so
# advertise that node's address. awk reads all its input (no early exit), so
# the pipeline cannot fail with SIGPIPE.
node_ip() {
    local address
    address=$(ip -4 route get 1.1.1.1 2>/dev/null |
        awk '{for (i = 1; i < NF; i++) if ($i == "src") address = $(i + 1)} END {print address}') || true
    [[ -n "$address" ]] || address=$(hostname -I | awk '{print $1}')
    printf '%s\n' "$address"
}

if [[ -n "${FAROL_PUBLIC_IP:-}" ]]; then
    PUBLIC_IP="$FAROL_PUBLIC_IP"
elif [[ -n "${SLURM_JOB_ID:-}" ]]; then
    PUBLIC_IP="$(node_ip)"
else
    PUBLIC_IP="100.68.8.71"
fi
DATA_DIR="$SCRATCH_DIR/data"
PYCACHE_DIR="$SCRATCH_DIR/pycache"

# One port pair per user, so several users can stream from the same server.
compute_ports() {
    local user_uid port_offset
    user_uid=$(id -u)
    port_offset=$((user_uid % 1000))
    signal_port=$((49100 + port_offset))
    stream_port=$((47998 + port_offset))

    printf '\nUser: %s (UID %s)\n' "$(id -un)" "$user_uid"
    printf 'Server:      %s\n' "$PUBLIC_IP"
    printf 'Signal port: %s (TCP)\n' "$signal_port"
    printf 'Stream port: %s (UDP)\n' "$stream_port"
    if [[ -n "${SLURM_JOB_ID:-}" ]]; then
        printf 'Node:        %s (job %s)\n' "${SLURMD_NODENAME:-$(hostname -s)}" "$SLURM_JOB_ID"
        printf 'Stop with:   scancel %s\n\n' "$SLURM_JOB_ID"
    else
        printf '\nNOTE: Not inside a Slurm job. On the HPC cluster GPUs are only visible\n'
        printf 'inside a job: use sbatch (or srun/salloc) to run this script.\n\n'
    fi
}

require_scratch() {
    mountpoint -q /scratch || {
        echo "ERROR: /scratch is not mounted." >&2
        exit 1
    }
    umask 077
    mkdir -p "$SCRATCH_DIR" "$DATA_DIR" "$PYCACHE_DIR"
}

# Copy SIF_SOURCE to this node's /scratch (local NVMe, much faster to load
# than the network storage) unless an identical copy is already there. A lock
# keeps concurrent jobs on the same node from copying it twice. Jobs still
# running an older copy keep it open, so replacing it is safe.
stage_sif() {
    local staged="$SCRATCH_DIR/farol-isaac.sif" lock_fd size available tmp

    exec {lock_fd}>"$SCRATCH_DIR/sif.lock"
    if ! flock -n "$lock_fd"; then
        printf 'Waiting for another job to finish copying the SIF to this node...\n'
        flock "$lock_fd"
    fi

    if [[ -f "$staged" && "$(stat -c '%s %Y' "$staged")" == "$(stat -c '%s %Y' "$SIF_SOURCE")" ]]; then
        printf 'Using %s (copy of %s)\n' "$staged" "$SIF_SOURCE"
    else
        size=$(stat -c %s "$SIF_SOURCE")
        available=$(df --output=avail -B1 "$SCRATCH_DIR" | tail -n 1)
        if ((size > available)); then
            printf 'ERROR: %s needs %s GiB on /scratch, only %s GiB free.\n' \
                "$SIF_SOURCE" $((size >> 30)) $((available >> 30)) >&2
            exit 1
        fi

        printf 'Copying %s (%s GiB) to %s.\n' "$SIF_SOURCE" $((size >> 30)) "$staged"
        printf 'This happens once per node, and again only after the image is rebuilt...\n'
        tmp=$(mktemp "$SCRATCH_DIR/.farol-isaac.sif.XXXXXX")
        cp --preserve=timestamps "$SIF_SOURCE" "$tmp" || {
            rm -f "$tmp"
            exit 1
        }
        mv -f "$tmp" "$staged"
    fi

    exec {lock_fd}>&-
    SIF="$staged"
}

require_sif() {
    [[ -r "$SIF_SOURCE" ]] || {
        echo "ERROR: Cannot read $SIF_SOURCE (build it with tools/build_sif.sh, or set FAROL_SIF)." >&2
        exit 1
    }
    case "$(realpath "$SIF_SOURCE")" in
        /scratch/*) SIF="$SIF_SOURCE" ;;
        *) stage_sif ;;
    esac
    # The fast importer cache never rescans paths it already knows, so a cache
    # from an older SIF can keep broken entries. Drop it after every rebuild.
    find "$DATA_DIR/cache/Kit" -name 'fast_importer.pickle*' ! -newer "$SIF" -delete 2>/dev/null || true
}

# Overlay selected home directories with SSD-backed ones, only inside the
# container. The rest of the real home remains accessible.
prepare_state_binds() {
    local state_dir="$SCRATCH_DIR/user-state" relative source_dir target_dir
    binds=(--bind "$SCRATCH_DIR:$SCRATCH_DIR")

    printf 'Preparing SSD-backed caches and configuration...\n'
    for relative in \
        .cache \
        .nv \
        .nvidia-omniverse \
        .local/share/ov \
        .config/omniverse
    do
        source_dir="$state_dir/$relative"
        target_dir="$HOME/$relative"

        # Bind destinations must exist; existing contents are preserved.
        mkdir -p "$source_dir" "$target_dir"
        binds+=(--bind "$source_dir:$target_dir")

        printf '  %s -> %s\n' "$target_dir" "$source_dir"
    done
}

# --nv only passes the driver libraries listed in Apptainer's nvliblist.conf,
# which lacks NGX, so DLSS fails ("Failed to create NGX context"). Bind it
# next to the other driver libraries, which --nv puts on LD_LIBRARY_PATH.
prepare_ngx_bind() {
    local ngx_lib
    # awk must read all of ldconfig's output: exiting early can kill ldconfig
    # with SIGPIPE, which pipefail turns into a failed launch.
    ngx_lib=$(ldconfig -p | awk '/libnvidia-ngx\.so\.1 .*x86-64/ && !found {print $NF; found = 1}')
    if [[ -n "$ngx_lib" ]]; then
        binds+=(--bind "$(readlink -f "$ngx_lib"):/.singularity.d/libs/libnvidia-ngx.so.1:ro")
    else
        echo "WARNING: libnvidia-ngx.so.1 not found on the host; DLSS will be unavailable." >&2
    fi
}

prepare_container_env() {
    container_env=(
        --env ACCEPT_EULA=Y
        --env OMNICLIENT_HUB_MODE=disabled
        --env "FAROL_DATA_DIR=$DATA_DIR"
        # The image is read-only and ships no .pyc files, so without this
        # Python recompiles every Kit module on every startup.
        --env "PYTHONPYCACHEPREFIX=$PYCACHE_DIR"
    )
    if [[ ${CUDA_VISIBLE_DEVICES+x} ]]; then
        container_env+=(--env "CUDA_VISIBLE_DEVICES=$CUDA_VISIBLE_DEVICES")
    fi
}

prepare_kit_args() {
    kit_args=(
        # Persist the fast importer's sys.path scan in ${cache} (~25 s otherwise).
        --/app/extensions/fastImporter/fileCache=true
        # Kit's own interpreter ignores PYTHON* variables by default, which
        # drops PYTHONPYCACHEPREFIX. --cleanenv keeps the host's out anyway.
        --/plugins/carb.scripting-python.plugin/pythonFlags/Py_IgnoreEnvironmentFlag=0
    )
}

prepare_livestream_args() {
    livestream_args=(
        --/exts/omni.kit.livestream.app/primaryStream/publicIp="$PUBLIC_IP"
        --/exts/omni.kit.livestream.app/primaryStream/signalPort="$signal_port"
        --/exts/omni.kit.livestream.app/primaryStream/streamPort="$stream_port"
    )
}

# Run every preparation step; leaves signal_port, stream_port, binds,
# container_env, kit_args, livestream_args and apptainer_flags set.
prepare_launch() {
    compute_ports
    require_scratch
    require_sif
    prepare_state_binds
    prepare_ngx_bind
    prepare_container_env
    prepare_kit_args
    prepare_livestream_args
    apptainer_flags=(
        --nv --cleanenv
        --no-mount cwd
        --home "$HOME:$HOME"
    )
}

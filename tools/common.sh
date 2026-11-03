# Shared helpers for run.sh and run_dev.sh. Source it, do not execute it.
#
# Environment overrides:
#   FAROL_SIF        SIF image to run (default: /scratch/$USER/farol-isaac/farol-isaac.sif)
#   FAROL_PUBLIC_IP  Address advertised to the streaming client (default: 100.68.8.71)

set -Eeuo pipefail
trap 'printf "ERROR at line %s: %s\n" "$LINENO" "$BASH_COMMAND" >&2' ERR

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRATCH_DIR="/scratch/$(id -un)/farol-isaac"
SIF="${FAROL_SIF:-$SCRATCH_DIR/farol-isaac.sif}"
PUBLIC_IP="${FAROL_PUBLIC_IP:-100.68.8.71}"
DATA_DIR="$SCRATCH_DIR/data"
PYCACHE_DIR="$SCRATCH_DIR/pycache"
OPTIX_CACHE_DIR="$SCRATCH_DIR/optix-cache"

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
    printf 'Stream port: %s (UDP)\n\n' "$stream_port"
}

require_scratch() {
    mountpoint -q /scratch || {
        echo "ERROR: /scratch is not mounted." >&2
        exit 1
    }
    umask 077
    mkdir -p "$SCRATCH_DIR" "$DATA_DIR" "$PYCACHE_DIR" "$OPTIX_CACHE_DIR"
}

require_sif() {
    [[ -r "$SIF" ]] || {
        echo "ERROR: Cannot read $SIF (build it with tools/build_sif.sh)." >&2
        exit 1
    }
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
    ngx_lib=$(ldconfig -p | awk '/libnvidia-ngx\.so\.1 .*x86-64/ {print $NF; exit}')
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
        # OptiX otherwise opens its cache in /var/tmp, which can fail on shared nodes.
        --env "OPTIX_CACHE_PATH=$OPTIX_CACHE_DIR"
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

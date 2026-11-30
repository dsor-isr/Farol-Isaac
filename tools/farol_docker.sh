#!/bin/bash
# Runs the farol CLI from the Docker image, for machines without Apptainer.
# Needs Docker with the NVIDIA Container Toolkit; no SIF, Slurm or /scratch.
#
# Usage: tools/farol_docker.sh [--build] [--dev] [-v] [farol options...] [SCENARIO.json]
#   --build  Build the image first (submodules must be checked out)
#   --dev    Run this repo's modules/ instead of the ones baked into the image
#   -v       Show Isaac Sim / Kit logs (farol --verbose)
# These come first; everything else is passed to farol, e.g.
#   tools/farol_docker.sh launch --headless sample_scenarios/calm_medusa.json
#   tools/farol_docker.sh --dev launch --livestream sample_scenarios/wavy_medusa.json
# Without --headless or --livestream, launch opens a window on $DISPLAY (X11).
#
# Environment overrides:
#   FAROL_IMAGE        Docker image tag (default: farol-isaac:latest)
#   ISAAC_SIM_VERSION  Base Isaac Sim image tag for --build (default: the Dockerfile's)
#   FAROL_DOCKER_DATA  Caches, logs and container home (default:
#                      /scratch/$USER/farol-isaac/docker if /scratch is mounted,
#                      ~/.cache/farol-isaac-docker otherwise)
#   FAROL_GPUS         docker --gpus value (default: all)
#   FAROL_PUBLIC_IP    Address advertised to the streaming client (default: this
#                      host's address)
#   FAROL_KIT_ARGS     Extra Kit arguments, shell-quoted
#   ROS_DOMAIN_ID, FASTDDS_BUILTIN_TRANSPORTS  Passed to the simulator when set
set -Eeuo pipefail
trap 'printf "ERROR at line %s: %s\n" "$LINENO" "$BASH_COMMAND" >&2' ERR

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
image="${FAROL_IMAGE:-farol-isaac:latest}"
if [[ -n "${FAROL_DOCKER_DATA:-}" ]]; then
    data_dir="$FAROL_DOCKER_DATA"
elif mountpoint -q /scratch; then
    data_dir="/scratch/$(id -un)/farol-isaac/docker"
else
    data_dir="${XDG_CACHE_HOME:-$HOME/.cache}/farol-isaac-docker"
fi

usage() { awk 'NR > 1 && /^#/ {sub(/^# ?/, ""); print; next} NR > 1 {exit}' "${BASH_SOURCE[0]}"; }

build=false dev=false
farol_global=()
while (($#)); do
    case "$1" in
        --build) build=true ;;
        --dev) dev=true ;;
        -v | --verbose) farol_global+=(--verbose) ;;
        -h | --help) usage; exit 0 ;;
        *) break ;;
    esac
    shift
done
if ! $build && ((! $#)); then
    usage >&2
    exit 1
fi

command -v docker >/dev/null || {
    echo "ERROR: docker not found." >&2
    exit 1
}

if $build || $dev; then
    for module in "$repo_root"/modules/*/; do
        if [[ -z "$(ls -A "$module")" ]]; then
            printf 'ERROR: %s is empty. Run: git submodule update --init --recursive\n' \
                "$module" >&2
            exit 1
        fi
    done
fi

if $build; then
    build_args=()
    if [[ -n "${ISAAC_SIM_VERSION:-}" ]]; then
        build_args+=(--build-arg "ISAAC_SIM_VERSION=$ISAAC_SIM_VERSION")
    fi
    docker build "${build_args[@]}" -f "$repo_root/docker/Dockerfile" -t "$image" "$repo_root"
    (($#)) || exit 0
fi

image_created=$(docker image inspect --format '{{.Created}}' "$image") || {
    echo "ERROR: cannot inspect image $image (build it with: tools/farol_docker.sh --build)." >&2
    exit 1
}

umask 077
mkdir -p "$data_dir"/{home,kit,pycache,work}
data_dir="$(cd "$data_dir" && pwd)"

# The fast importer cache never rescans paths it already knows (see common.sh),
# so drop it whenever the image or the module source changes.
importer_key="$image_created dev=$dev"
if [[ "$(cat "$data_dir/importer_key" 2>/dev/null || true)" != "$importer_key" ]]; then
    find "$data_dir/kit/cache" -name 'fast_importer.pickle*' -delete 2>/dev/null || true
    printf '%s\n' "$importer_key" >"$data_dir/importer_key"
fi

# The caller's UID/GID: files under $data_dir stay theirs, and Fast DDS shared
# memory (--ipc host) is readable by ROS nodes they run on the host.
docker_args=(
    --rm --init --interactive --no-healthcheck
    --gpus "${FAROL_GPUS:-all}"
    --network host --ipc host
    --user "$(id -u):$(id -g)"
    --workdir /farol-data/work
    --volume "$data_dir:/farol-data"
    --volume /etc/passwd:/etc/passwd:ro
    --volume /etc/group:/etc/group:ro
    --env HOME=/farol-data/home
    --env "USER=$(id -un)"
    # Isaac's python.sh does not forward signals, so signal the whole group.
    --env TINI_KILL_PROCESS_GROUP=1
    --env NVIDIA_DRIVER_CAPABILITIES=all
    --env OMNICLIENT_HUB_MODE=disabled
    --env FAROL_DATA_DIR=/farol-data/kit
    --env PYTHONPYCACHEPREFIX=/farol-data/pycache
)
if [[ -t 0 && -t 1 ]]; then
    docker_args+=(--tty)
fi
for name in ROS_DOMAIN_ID FASTDDS_BUILTIN_TRANSPORTS; do
    if [[ -n "${!name:-}" ]]; then
        docker_args+=(--env "$name=${!name}")
    fi
done

if $dev; then
    # Same links as the Dockerfile makes, refreshed so new extensions are found.
    extensions_dir="$data_dir/extensions"
    mkdir -p "$extensions_dir"
    for link in "$extensions_dir"/*; do
        target="$(readlink "$link" || true)"
        [[ -n "$target" && ! -d "$repo_root/${target#/opt/farol/}" ]] && rm -f "$link"
    done
    for ext in "$repo_root"/modules/*/exts/*/ "$repo_root"/modules/*/source/exts/*/; do
        [[ -d "$ext" ]] || continue
        ext="${ext%/}"
        ln -sfn "/opt/farol/${ext#"$repo_root"/}" "$extensions_dir/$(basename "$ext")"
    done
    docker_args+=(
        --volume "$repo_root/modules:/opt/farol/modules"
        --volume "$extensions_dir:/opt/farol/extensions:ro"
    )
fi

# Host files are mounted one by one, read-only, under their own absolute path.
farol_args=()
launch=false headless=false livestream=false
for arg in "$@"; do
    case "$arg" in
        launch) launch=true ;;
        --headless) headless=true ;;
        --livestream) livestream=true ;;
    esac
    if [[ -f "$arg" ]]; then
        arg="$(realpath "$arg")"
        docker_args+=(--mount "type=bind,source=$arg,target=$arg,readonly")
    fi
    farol_args+=("$arg")
done

# See prepare_kit_args in common.sh.
kit_args=(
    --/app/extensions/fastImporter/fileCache=true
    --/plugins/carb.scripting-python.plugin/pythonFlags/Py_IgnoreEnvironmentFlag=0
)

if $livestream; then
    public_ip="${FAROL_PUBLIC_IP:-}"
    if [[ -z "$public_ip" ]]; then
        public_ip=$(ip -4 route get 1.1.1.1 2>/dev/null |
            awk '{for (i = 1; i < NF; i++) if ($i == "src") a = $(i + 1)} END {print a}') || true
    fi
    [[ -n "$public_ip" ]] || public_ip=127.0.0.1
    # Same per-user ports as common.sh.
    port_offset=$(($(id -u) % 1000))
    signal_port=$((49100 + port_offset))
    stream_port=$((47998 + port_offset))
    printf 'Streaming on %s: signal %s (TCP), stream %s (UDP)\n' \
        "$public_ip" "$signal_port" "$stream_port"
    kit_args+=(
        --/exts/omni.kit.livestream.app/primaryStream/publicIp="$public_ip"
        --/exts/omni.kit.livestream.app/primaryStream/signalPort="$signal_port"
        --/exts/omni.kit.livestream.app/primaryStream/streamPort="$stream_port"
    )
elif $launch && ! $headless; then
    [[ -n "${DISPLAY:-}" ]] || {
        echo "ERROR: DISPLAY is not set; use --headless or --livestream." >&2
        exit 1
    }
    docker_args+=(--env "DISPLAY=$DISPLAY")
    if [[ -d /tmp/.X11-unix ]]; then
        docker_args+=(--volume /tmp/.X11-unix:/tmp/.X11-unix:ro)
    fi
    xauthority="${XAUTHORITY:-$HOME/.Xauthority}"
    if [[ -f "$xauthority" ]]; then
        docker_args+=(
            --mount "type=bind,source=$xauthority,target=/farol-xauthority,readonly"
            --env XAUTHORITY=/farol-xauthority
        )
    fi
fi

farol_kit_args="$(printf '%q ' "${kit_args[@]}")${FAROL_KIT_ARGS:-}"
docker_args+=(--env "FAROL_KIT_ARGS=$farol_kit_args")

exec docker run "${docker_args[@]}" "$image" "${farol_global[@]}" "${farol_args[@]}"

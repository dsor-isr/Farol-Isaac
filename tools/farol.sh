#!/bin/bash
# Runs a scenario with the extensions baked into the SIF, streamed over WebRTC.
#
# Usage: tools/run.sh [-v] [farol launch options...] SCENARIO.json
#   -v  Show Isaac Sim / Kit logs (farol --verbose)
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

(($#)) || {
    echo "Usage: $(basename "$0") [-v] [farol launch options...] SCENARIO.json" >&2
    exit 1
}

farol_global=()
if [[ "$1" == -v || "$1" == --verbose ]]; then
    farol_global+=(--verbose)
    shift
fi

prepare_launch

# The current directory is not mounted, so pass files as absolute paths and
# bind their folder when it is outside the mounted home and scratch.
launch_args=()
for arg in "$@"; do
    if [[ -f "$arg" ]]; then
        arg="$(realpath "$arg")"
        case "$arg" in
            "$HOME"/* | "$SCRATCH_DIR"/*) ;;
            *) binds+=(--bind "$(dirname "$arg")") ;;
        esac
    fi
    launch_args+=("$arg")
done

# Read by the CLI (lib/app.py) and appended to every Kit command line.
farol_kit_args="$(printf '%q ' "${kit_args[@]}" "${livestream_args[@]}")"

printf '\nStarting farol...\n'
exec apptainer run \
    "${apptainer_flags[@]}" \
    "${container_env[@]}" \
    --env "FAROL_KIT_ARGS=$farol_kit_args" \
    "${binds[@]}" \
    "$SIF" \
    "${farol_global[@]}" "${launch_args[@]}"

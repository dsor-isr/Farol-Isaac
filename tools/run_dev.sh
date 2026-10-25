#!/bin/bash
# Runs the Isaac Sim editor, streamed over WebRTC, with this repo's modules/
# mounted over the ones baked into the SIF. dev_startup.py registers the
# modules' extensions (Extension Manager: THIRD PARTY tab) and enables them.
# Extension Python edits on the host are hot-reloaded by Kit; no rebuild needed.
#
# Usage: tools/run_dev.sh [kit args...]
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

prepare_launch
binds+=(
    --bind "$REPO_ROOT/modules:/opt/farol/modules"
    --bind "$REPO_ROOT/tools:$REPO_ROOT/tools:ro"
)

printf '\nLive source: %s -> /opt/farol/modules\n' "$REPO_ROOT/modules"
printf 'Every extension found there is enabled at startup. Python edits\n'
printf 'hot-reload; after changing extension.toml, disable and re-enable the\n'
printf 'extension in the Extension Manager.\n'

printf '\nStarting Isaac Sim...\n'
exec apptainer exec \
    "${apptainer_flags[@]}" \
    "${container_env[@]}" \
    --pwd /isaac-sim \
    "${binds[@]}" \
    "$SIF" \
    bash -c '
        set -Eeuo pipefail

        # Same ROS setup as the image entry point (docker/farol).
        export ROS_DISTRO="jazzy"
        export RMW_IMPLEMENTATION="rmw_fastrtps_cpp"
        export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+${LD_LIBRARY_PATH}:}${ISAAC_SIM_ROOT}/exts/isaacsim.ros2.core/jazzy/lib"
        export FAROL_ROS_OVERLAY="${FAROL_ROS_OVERLAY:-/opt/farol/ros_overlay}"
        export LD_LIBRARY_PATH="${LD_LIBRARY_PATH}:${FAROL_ROS_OVERLAY}/lib"
        export PYTHONPATH="${PYTHONPATH:+${PYTHONPATH}:}${FAROL_ROS_OVERLAY}/lib/python3.12/site-packages"
        export AMENT_PREFIX_PATH="${FAROL_ROS_OVERLAY}${AMENT_PREFIX_PATH:+:${AMENT_PREFIX_PATH}}"

        startup_script="${1:?Missing startup script}"
        shift

        exec ./runheadless.sh \
            --portable-root "$FAROL_DATA_DIR" \
            --exec "$startup_script" \
            "$@"
    ' bash "$REPO_ROOT/tools/dev_startup.py" "${kit_args[@]}" "${livestream_args[@]}" "$@"

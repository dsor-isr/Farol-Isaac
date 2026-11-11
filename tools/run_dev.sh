#!/bin/bash
#SBATCH --job-name=farol-dev
#SBATCH --account=dsor
#SBATCH --gres=gpu:1
#SBATCH --cpus-per-task=16
#SBATCH --mem=64G
#SBATCH --time=04:00:00
#SBATCH --no-requeue
#SBATCH --output=%x-%j.out
#
# Runs the Isaac Sim editor, streamed over WebRTC, with this repo's modules/
# mounted over the ones baked into the SIF. dev_startup.py registers the
# modules' extensions (Extension Manager: THIRD PARTY tab) and enables them.
# Extension Python edits on the host are hot-reloaded by Kit; no rebuild needed.
#
# Usage: tools/run_dev.sh [kit args...]
#        sbatch [sbatch options...] tools/run_dev.sh [kit args...]
# Under sbatch, output (and the streaming address) goes to farol-dev-<jobid>.out.

# sbatch runs a copy of this script from Slurm's spool directory, so find
# tools/ through the job's original command when it is not next to us.
tools_dir="${FAROL_TOOLS_DIR:-$(dirname "${BASH_SOURCE[0]}")}"
if [[ ! -f "$tools_dir/common.sh" && -n "${SLURM_JOB_ID:-}" ]]; then
    tools_dir="$(dirname "$(scontrol show job "$SLURM_JOB_ID" -o | sed -n 's/.* Command=\([^ ]*\).*/\1/p')")"
fi
[[ -f "$tools_dir/common.sh" ]] || {
    echo "ERROR: Cannot find tools/common.sh; set FAROL_TOOLS_DIR to the repo's tools folder." >&2
    exit 1
}
FAROL_TOOLS_DIR="$(cd "$tools_dir" && pwd)"
export FAROL_TOOLS_DIR
source "$FAROL_TOOLS_DIR/common.sh"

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

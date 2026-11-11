#!/bin/bash
#SBATCH --job-name=farol
#SBATCH --account=dsor
#SBATCH --gres=gpu:1
#SBATCH --cpus-per-task=16
#SBATCH --mem=64G
#SBATCH --time=04:00:00
#SBATCH --no-requeue
#SBATCH --output=%x-%j.out
#
# Runs a scenario with the extensions baked into the SIF, streamed over WebRTC.
#
# Usage: tools/farol.sh [-v] [farol launch options...] SCENARIO.json
#        sbatch [sbatch options...] tools/farol.sh [-v] [farol options...]
#   -v  Show Isaac Sim / Kit logs (farol --verbose)
# Under sbatch, output (and the streaming address) goes to farol-<jobid>.out.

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

(($#)) || {
    echo "Usage: farol.sh [-v] [farol launch options...] SCENARIO.json" >&2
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

#!/bin/bash
# One job per scenario file in SCENARIO_DIR (default ~/scenarios), one GPU each.
#   N=$(ls ~/scenarios/*.json | wc -l)
#   sbatch --array=0-$((N-1)) slurm/farol-sweep.sbatch
#SBATCH --job-name=farol-sweep
#SBATCH --gres=gpu:1
#SBATCH --cpus-per-task=16
#SBATCH --mem=64G
#SBATCH --time=01:00:00
#SBATCH --output=%x-%A_%a.out
# Farol Isaac on the ISR HPC cluster. See docs/Examples/05-DSOR-HPC-SLURM.md.
# Settings (override with: sbatch --export=ALL,NAME=value ...):
#   FAROL_DIR   checkout of Farol-Isaac          (default: $HOME/Farol-Isaac)
#   NAS_SIF     image to copy to the node        (default: /storage/anubis-nas/dsor/farol-isaac.sif)
set -euo pipefail
FAROL_DIR=${FAROL_DIR:-$HOME/Farol-Isaac}
NAS_SIF=${NAS_SIF:-/storage/anubis-nas/dsor/farol-isaac.sif}
export FAROL_SIF=/scratch/$USER/farol-isaac/farol-isaac.sif

# /scratch is local to each node: copy the image once per node, reuse it after.
if [ ! -f "$FAROL_SIF" ] || [ "$NAS_SIF" -nt "$FAROL_SIF" ]; then
    mkdir -p "$(dirname "$FAROL_SIF")"
    rsync -a "$NAS_SIF" "$FAROL_SIF.part" && mv "$FAROL_SIF.part" "$FAROL_SIF"
fi

SCENARIO_DIR=${SCENARIO_DIR:-$HOME/scenarios}
FILES=("$SCENARIO_DIR"/*.json)
SCENARIO=${FILES[$SLURM_ARRAY_TASK_ID]}
echo "Task $SLURM_ARRAY_TASK_ID runs $SCENARIO on $(hostname)"

exec "$FAROL_DIR/tools/farol.sh" launch --headless "$SCENARIO"

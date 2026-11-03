#!/bin/bash
# The Isaac Sim editor with modules/ mounted live, streamed to your laptop.
#   sbatch slurm/farol-dev.sbatch
#SBATCH --job-name=farol-dev
#SBATCH --gres=gpu:1
#SBATCH --cpus-per-task=16
#SBATCH --mem=64G
#SBATCH --time=04:00:00
#SBATCH --output=%x-%j.out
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

export FAROL_PUBLIC_IP=$(ip -4 -o addr show ens3 | awk '{print $4}' | cut -d/ -f1)

echo "Stop the session with:  scancel $SLURM_JOB_ID"
exec "$FAROL_DIR/tools/run_dev.sh"

#!/bin/bash
# Build the farol-isaac SIF on a node WITHOUT Docker, from apptainer/farol-isaac.def, straight into
# this node's /scratch (where the run scripts look for it), and also publish it to the group storage.
#   cd ~/Farol-Isaac && git submodule update --init --recursive
#   sbatch --nodelist=hpc02 slurm/build-sif.sbatch
# Run it from the repository root (the definition file's paths are relative to it).
# Based on the cluster's build-sif.sbatch (hpc-docs: docs/user-guide/examples/build-sif.sbatch).
#SBATCH --job-name=farol-build-sif
#SBATCH --cpus-per-task=8
#SBATCH --mem=64G
#SBATCH --time=02:00:00
#SBATCH --output=%x-%N-%j.out
set -euo pipefail
cd "${SLURM_SUBMIT_DIR:?}"
[ -f apptainer/farol-isaac.def ] || { echo "Submit from the Farol-Isaac repository root." >&2; exit 1; }
for m in modules/*/; do
    [ -n "$(ls -A "$m")" ] || { echo "ERROR: $m is empty. Run: git submodule update --init --recursive" >&2; exit 1; }
done

NAS_SIF=${NAS_SIF:-/storage/anubis-nas/dsor/farol-isaac.sif}     # set NAS_SIF= (empty) to skip publishing
SIF=/scratch/$USER/farol-isaac/farol-isaac.sif
BUILD="/scratch/$USER/$SLURM_JOB_ID"
export APPTAINER_CACHEDIR="$BUILD/cache" APPTAINER_TMPDIR="$BUILD/tmp"
mkdir -p "$(dirname "$SIF")" "$APPTAINER_CACHEDIR" "$APPTAINER_TMPDIR"
trap 'rm -rf "$BUILD" "$SIF.part"' EXIT

# "Creating SIF file..." can run for many minutes with no output on a large image.
# The "warn rootless ... EPERM on setxattr" lines are harmless in a rootless build: hide them.
apptainer build "$SIF.part" apptainer/farol-isaac.def 2> >(grep -v "(usually) harmless EPERM on setxattr" >&2)
[ -f "$SIF" ] && mv "$SIF" "$SIF.prev"
mv "$SIF.part" "$SIF"
ls -lh "$SIF"

if [ -n "$NAS_SIF" ]; then
    mkdir -p "$(dirname "$NAS_SIF")"
    rsync -a "$SIF" "$NAS_SIF.part" && mv "$NAS_SIF.part" "$NAS_SIF"
    echo "Published to $NAS_SIF"
fi

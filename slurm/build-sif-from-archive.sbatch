#!/bin/bash
# Convert a `docker save` archive into a SIF on a node's /scratch, then copy it to the group storage.
# Build the archive on a machine with Docker (see docs/Examples/05-DSOR-HPC-SLURM.md), copy it to your
# home, then:
#   sbatch slurm/build-sif-from-archive.sbatch ~/farol-isaac.tar
# Based on the cluster's build-sif.sbatch (hpc-docs: docs/user-guide/examples/build-sif.sbatch).
#SBATCH --job-name=farol-build-sif
#SBATCH --cpus-per-task=8
#SBATCH --mem=64G
#SBATCH --time=02:00:00
#SBATCH --output=%x-%N-%j.out
set -euo pipefail
TAR=${1:?usage: sbatch build-sif-from-archive.sbatch <docker-save.tar>}
NAS_SIF=${NAS_SIF:-/storage/anubis-nas/dsor/farol-isaac.sif}

BUILD="/scratch/$USER/$SLURM_JOB_ID"
export APPTAINER_CACHEDIR="$BUILD/cache" APPTAINER_TMPDIR="$BUILD/tmp"
mkdir -p "$APPTAINER_CACHEDIR" "$APPTAINER_TMPDIR" "$(dirname "$NAS_SIF")"
trap 'rm -rf "$BUILD"' EXIT

# "Creating SIF file..." can run for many minutes with no output on a large image.
# Hide the harmless "warn rootless ... EPERM on setxattr" lines of a rootless build.
apptainer build "$BUILD/farol-isaac.sif" "docker-archive://$(realpath "$TAR")" \
    2> >(grep -v "(usually) harmless EPERM on setxattr" >&2)
if [ -e "$NAS_SIF" ]; then mv "$NAS_SIF" "$NAS_SIF.prev"; fi
rsync -a "$BUILD/farol-isaac.sif" "$NAS_SIF.part" && mv "$NAS_SIF.part" "$NAS_SIF"
ls -lh "$NAS_SIF"

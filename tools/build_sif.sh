#!/bin/bash
# Builds the farol-isaac Docker image and converts it into an Apptainer SIF.
#
# Usage: tools/build_sif.sh
#
# Environment overrides:
#   FAROL_SIF          Output SIF (default: /scratch/$USER/farol-isaac/farol-isaac.sif)
#   ISAAC_SIM_VERSION  Base Isaac Sim image tag (default: the Dockerfile's)
#   FAROL_IMAGE        Docker image tag (default: farol-isaac:latest)
set -Eeuo pipefail
trap 'printf "ERROR at line %s: %s\n" "$LINENO" "$BASH_COMMAND" >&2' ERR

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch_dir="/scratch/$(id -un)/farol-isaac"
sif="${FAROL_SIF:-$scratch_dir/farol-isaac.sif}"
image="${FAROL_IMAGE:-farol-isaac:latest}"

for module in "$repo_root"/modules/*/; do
    if [[ -z "$(ls -A "$module")" ]]; then
        printf 'ERROR: %s is empty. Run: git submodule update --init --recursive\n' \
            "$module" >&2
        exit 1
    fi
done

build_args=()
if [[ -n "${ISAAC_SIM_VERSION:-}" ]]; then
    build_args+=(--build-arg "ISAAC_SIM_VERSION=$ISAAC_SIM_VERSION")
fi

printf '\nBuilding Docker image %s\n' "$image"
docker build "${build_args[@]}" -f "$repo_root/docker/Dockerfile" -t "$image" "$repo_root"

umask 022
mkdir -p "$(dirname "$sif")"
stage=$(mktemp -d "$(dirname "$sif")/build-XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/tmp"

printf '\nConverting %s into a SIF\n' "$image"
APPTAINER_TMPDIR="$stage/tmp" \
    apptainer build "$stage/farol-isaac.sif" "docker-daemon://$image"

if [[ -e "$sif" ]]; then
    mv "$sif" "$sif.prev"
    printf 'Previous SIF preserved in %s\n' "$sif.prev"
fi
mv "$stage/farol-isaac.sif" "$sif"

printf '\nBuilt %s\n' "$sif"

#!/bin/bash
# Install ROS 2 Jazzy + farol2_interfaces on a node's /scratch ahead of time (a few minutes).
#   sbatch --nodelist=hpc02 slurm/setup-ros2.sbatch
#SBATCH --job-name=farol-ros2-setup
#SBATCH --cpus-per-task=8
#SBATCH --mem=16G
#SBATCH --time=01:00:00
#SBATCH --output=%x-%N-%j.out
set -euo pipefail
FAROL_DIR=${FAROL_DIR:-$HOME/Farol-Isaac}
exec "$FAROL_DIR/slurm/ros2-setup.sh"

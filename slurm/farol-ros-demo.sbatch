#!/bin/bash
# Simulator + a ROS 2 client in ONE job (they must share the node): drive the vessel forward for
# 30 s while recording a bag, then copy the bag to your home.
#   sbatch slurm/farol-ros-demo.sbatch   ->   ~/farol-bags/<jobid>/
#SBATCH --job-name=farol-ros-demo
#SBATCH --gres=gpu:1
#SBATCH --cpus-per-task=16
#SBATCH --mem=64G
#SBATCH --time=00:30:00
#SBATCH --output=%x-%j.out
set -euo pipefail
FAROL_DIR=${FAROL_DIR:-$HOME/Farol-Isaac}
NAS_SIF=${NAS_SIF:-/storage/anubis-nas/dsor/farol-isaac.sif}
SCENARIO=${SCENARIO:-$FAROL_DIR/sample_scenarios/calm_medusa.json}
NS=${NS:-medusa_yellow0}
export FAROL_SIF=/scratch/$USER/farol-isaac/farol-isaac.sif
export ROS_DOMAIN_ID=${ROS_DOMAIN_ID:-$((SLURM_JOB_ID % 100))}      # keeps jobs on a node apart
export APPTAINERENV_ROS_DOMAIN_ID=$ROS_DOMAIN_ID                   # farol.sh uses --cleanenv
export APPTAINERENV_FASTDDS_BUILTIN_TRANSPORTS=UDPv4
ROS2="$FAROL_DIR/slurm/ros2.sh"
WORK=/scratch/$USER/$SLURM_JOB_ID
mkdir -p "$WORK"

if [ ! -f "$FAROL_SIF" ] || [ "$NAS_SIF" -nt "$FAROL_SIF" ]; then
    mkdir -p "$(dirname "$FAROL_SIF")"
    rsync -a "$NAS_SIF" "$FAROL_SIF.part" && mv "$FAROL_SIF.part" "$FAROL_SIF"
fi
"$FAROL_DIR/slurm/ros2-setup.sh"

"$FAROL_DIR/tools/farol.sh" launch --headless "$SCENARIO" &
SIM=$!
trap 'kill $SIM 2>/dev/null || true; wait $SIM 2>/dev/null || true; rm -rf "$WORK"' EXIT

echo "Waiting for /$NS/sim/position ..."
for _ in $(seq 1 120); do
    "$ROS2" ros2 topic list 2>/dev/null | grep -q "^/$NS/sim/position$" && break
    kill -0 $SIM 2>/dev/null || { echo "Simulator exited early" >&2; exit 1; }
    sleep 5
done

"$ROS2" ros2 bag record -o "$WORK/bag" /clock "/$NS/sim/position" "/$NS/sim/body_velocity" \
    "/$NS/measurement/imu" "/$NS/measurement/thruster_rpm" &
BAG=$!
timeout 30 "$ROS2" ros2 topic pub -r 10 "/$NS/allocation/rpm_command" \
    farol2_interfaces/msg/ThrusterRPM "{rpm: [1500.0, 1500.0, 0.0, 0.0]}" || true
kill -INT $BAG; wait $BAG || true

mkdir -p "$HOME/farol-bags/$SLURM_JOB_ID"
cp -r "$WORK/bag" "$HOME/farol-bags/$SLURM_JOB_ID/"
echo "Bag copied to $HOME/farol-bags/$SLURM_JOB_ID/bag"

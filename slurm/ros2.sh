#!/bin/bash
# Run any ROS 2 command inside the Jazzy image on this node, with farol2_interfaces available.
#   slurm/ros2.sh ros2 topic list
#   slurm/ros2.sh ros2 topic echo /medusa_yellow0/sim/position --once
# Needs slurm/ros2-setup.sh to have run on this node.
#   ROS_DOMAIN_ID  must match the simulator's (default 0)
set -euo pipefail
ROS_SIF=${ROS_SIF:-/scratch/$USER/containers/ros-jazzy.sif}
FAROL_WS=${FAROL_WS:-/scratch/$USER/farol_ws}
[ -f "$ROS_SIF" ] || { echo "No ROS image on $(hostname). Run slurm/ros2-setup.sh first (see docs)." >&2; exit 1; }

exec apptainer exec --cleanenv \
    --bind "/scratch/$USER" \
    --env "ROS_DOMAIN_ID=${ROS_DOMAIN_ID:-0}" \
    --env "RMW_IMPLEMENTATION=rmw_fastrtps_cpp" \
    --env "FASTDDS_BUILTIN_TRANSPORTS=UDPv4" \
    "$ROS_SIF" bash -c '
        source /opt/ros/jazzy/setup.bash
        [ -f "'"$FAROL_WS"'/install/setup.bash" ] && source "'"$FAROL_WS"'/install/setup.bash"
        exec "$@"' bash "$@"

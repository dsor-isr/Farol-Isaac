#!/bin/bash
# Installs ROS 2 Jazzy and farol2_interfaces on THIS node's /scratch, as the cluster has no ROS 2.
# Nothing is installed system-wide: it builds an Apptainer image of ros:jazzy-ros-base and
# compiles farol2_interfaces inside it. Idempotent: does nothing when already installed.
# /scratch is local to each node, so run it on every node you use (the sbatch scripts do).
#
#   FAROL_DIR  checkout of Farol-Isaac (default $HOME/Farol-Isaac), needs the farol2 submodule
set -euo pipefail
FAROL_DIR=${FAROL_DIR:-$HOME/Farol-Isaac}
ROS_SIF=${ROS_SIF:-/scratch/$USER/containers/ros-jazzy.sif}
FAROL_WS=${FAROL_WS:-/scratch/$USER/farol_ws}
IFACES=$FAROL_DIR/modules/farol2/farol2_interfaces

mkdir -p "$(dirname "$ROS_SIF")" "$FAROL_WS/src"

(
    flock 9    # jobs starting together on one node wait for a single build
    if [ ! -f "$ROS_SIF" ]; then
        BUILD="/scratch/$USER/ros2-build-$$"
        export APPTAINER_CACHEDIR="$BUILD/cache" APPTAINER_TMPDIR="$BUILD/tmp"
        mkdir -p "$APPTAINER_CACHEDIR" "$APPTAINER_TMPDIR"
        trap 'rm -rf "$BUILD"' EXIT
        echo "Building $ROS_SIF on $(hostname)"
        apptainer build "$ROS_SIF.part" docker://ros:jazzy-ros-base
        mv "$ROS_SIF.part" "$ROS_SIF"
    fi

    [ -d "$IFACES" ] && [ -n "$(ls -A "$IFACES")" ] || {
        echo "ERROR: $IFACES is empty. Run: git -C $FAROL_DIR submodule update --init --recursive" >&2
        exit 1
    }
    if [ ! -f "$FAROL_WS/install/setup.bash" ]; then
        echo "Building farol2_interfaces in $FAROL_WS"
        rm -rf "$FAROL_WS/src/farol2_interfaces"
        cp -r "$IFACES" "$FAROL_WS/src/farol2_interfaces"
        apptainer exec --cleanenv --bind "$FAROL_WS" "$ROS_SIF" bash -c \
            "source /opt/ros/jazzy/setup.bash && cd '$FAROL_WS' && \
             colcon build --merge-install --packages-select farol2_interfaces --cmake-args -DBUILD_TESTING=OFF"
    fi
) 9>"/scratch/$USER/ros2-setup.lock"

echo "ROS 2 ready on $(hostname): $ROS_SIF, workspace $FAROL_WS"

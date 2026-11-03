#!/usr/bin/env python3
"""Print the surge (forward body velocity, m/s) recorded in a bag by slurm/farol-ros-demo.sbatch.

Run it inside the ROS 2 image, on the node where it was installed:
    srun --nodelist=<node> -t 0:10:00 slurm/ros2.sh python3 slurm/bag-surge.py ~/farol-bags/<jobid>/bag
    ... bag-surge.py BAG --csv > surge.csv      # every sample, to plot on your own computer

surge is geometry_msgs/Vector3 x of /<ns>/sim/body_velocity, in the FRD body frame: positive is forward.
"""
import argparse
import sys

import rosbag2_py
from geometry_msgs.msg import Vector3
from rclpy.serialization import deserialize_message


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("bag")
    parser.add_argument("--ns", default="medusa_yellow0")
    parser.add_argument("--every", type=float, default=2.0, help="seconds between printed rows")
    parser.add_argument("--csv", action="store_true", help="print every sample as CSV")
    args = parser.parse_args()
    topic = f"/{args.ns}/sim/body_velocity"

    reader = rosbag2_py.SequentialReader()
    reader.open(rosbag2_py.StorageOptions(uri=args.bag, storage_id="mcap"), rosbag2_py.ConverterOptions("", ""))
    reader.set_filter(rosbag2_py.StorageFilter(topics=[topic]))

    samples = []
    while reader.has_next():
        _, data, stamp_ns = reader.read_next()
        samples.append((stamp_ns * 1e-9, deserialize_message(data, Vector3).x))
    if not samples:
        print(f"No messages on {topic} in {args.bag}", file=sys.stderr)
        return 1

    t0 = samples[0][0]
    if args.csv:
        print("t_s,surge_m_s")
        for t, v in samples:
            print(f"{t - t0:.3f},{v:.4f}")
        return 0

    print(f"{topic}: {len(samples)} samples over {samples[-1][0] - t0:.1f} s")
    print("   t [s]   surge [m/s]")
    next_print = 0.0
    for t, v in samples:
        if t - t0 >= next_print:
            print(f"{t - t0:8.1f}   {v:10.3f}")
            next_print += args.every
    print(f"max surge {max(v for _, v in samples):.3f} m/s, final {samples[-1][1]:.3f} m/s")
    return 0


if __name__ == "__main__":
    sys.exit(main())

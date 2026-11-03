# ROS 2 workflows

Topic names assume the first Medusa, `/medusa_yellow0`. Full list: [ROS 2 interface](../Architecture/02-ROS2-Interface.md). The simulator publishes with ROS 2 Jazzy and `rmw_fastrtps_cpp`, so use Jazzy on the consuming side too.

> On the HPC cluster ROS 2 is not installed. Install it on your `/scratch` and prefix commands with `slurm/ros2.sh`, see [section 4 of the HPC guide](05-DSOR-HPC-SLURM.md#4-ros-2-on-the-cluster).

## Install farol2_interfaces on the consumer side

Reading standard topics (`sim/*`, IMU, images, `/tf`, `/clock`) needs nothing extra. Publishing `ThrusterRPM` needs farol2's message package:

```bash
source /opt/ros/jazzy/setup.bash
mkdir -p ~/farol_ws/src && cd ~/farol_ws/src
git clone --depth 1 git@github.com:dsor-isr/farol2.git
cd ~/farol_ws
colcon build --merge-install --packages-select farol2_interfaces --cmake-args -DBUILD_TESTING=OFF
source ~/farol_ws/install/setup.bash
ros2 interface show farol2_interfaces/msg/ThrusterRPM
```

(If the repository layout differs, `farol2_interfaces` is the folder the Dockerfile copies from `modules/farol2/farol2_interfaces`.)

## Look around

```bash
ros2 topic list
ros2 topic hz /medusa_yellow0/measurement/imu
ros2 topic echo /medusa_yellow0/sim/position --once
ros2 topic echo /clock --once
```

## Drive the vessel

Four thrusters, in this order: portside horizontal, starboard horizontal, portside vertical, starboard vertical. Below 430 RPM is a dead zone.

```bash
# both horizontal thrusters forward
ros2 topic pub -r 10 /medusa_yellow0/allocation/rpm_command farol2_interfaces/msg/ThrusterRPM \
  "{rpm: [1500.0, 1500.0, 0.0, 0.0]}"
```

```bash
# turn on the spot: port forward, starboard reverse
ros2 topic pub -r 10 /medusa_yellow0/allocation/rpm_command farol2_interfaces/msg/ThrusterRPM \
  "{rpm: [1500.0, -1500.0, 0.0, 0.0]}"
```

```bash
# dive: vertical thrusters push down
ros2 topic pub -r 10 /medusa_yellow0/allocation/rpm_command farol2_interfaces/msg/ThrusterRPM \
  "{rpm: [0.0, 0.0, 1500.0, 1500.0]}"
```

Watch the effect:

```bash
ros2 topic echo /medusa_yellow0/sim/body_velocity
ros2 topic echo /medusa_yellow0/measurement/thruster_rpm   # lags the command (delay 0.345 s, pole 7.2 rad/s)
```

A wrong array length is ignored with a warning in the simulator log.

## A Python controller

```python
import rclpy
from rclpy.node import Node
from farol2_interfaces.msg import ThrusterRPM
from geometry_msgs.msg import Vector3


class Forward(Node):
    def __init__(self):
        super().__init__("forward_demo", namespace="medusa_yellow0")
        self.pub = self.create_publisher(ThrusterRPM, "allocation/rpm_command", 1)
        self.create_subscription(Vector3, "sim/body_velocity", self.on_vel, 10)
        self.create_timer(0.1, self.tick)

    def tick(self):
        msg = ThrusterRPM()
        msg.rpm = [1500.0, 1500.0, 0.0, 0.0]
        self.pub.publish(msg)

    def on_vel(self, v):
        self.get_logger().info(f"surge {v.x:.2f} m/s", throttle_duration_sec=1.0)


rclpy.init()
rclpy.spin(Forward())
```

Run your nodes with `use_sim_time:=true` so they follow `/clock`.

## Record a bag

```bash
ros2 bag record -o medusa_run \
  /clock /tf \
  /medusa_yellow0/sim/position /medusa_yellow0/sim/orientation \
  /medusa_yellow0/measurement/imu /medusa_yellow0/measurement/thruster_rpm \
  /medusa_yellow0/allocation/rpm_command \
  /medusa_yellow0/sensors/Camera/rgb/compressed
```

Prefer `rgb/compressed` to `rgb` for bags: it is JPEG and much smaller.

## Read surge from a bag

Surge is the forward body velocity, `x` of `sim/body_velocity` (positive forward). On the HPC, after `slurm/farol-ros-demo.sbatch`:

```bash
srun --nodelist=<node> -t 0:10:00 slurm/ros2.sh python3 slurm/bag-surge.py ~/farol-bags/<jobid>/bag
srun --nodelist=<node> -t 0:10:00 slurm/ros2.sh python3 slurm/bag-surge.py ~/farol-bags/<jobid>/bag --csv > surge.csv
```

On the DSOR HPC with both horizontal thrusters at 1500 RPM, surge rose from 0 to a steady 0.56 m/s in about 15 s. The first command prints a table every 2 s; the second writes every sample so you can plot it on your own computer. Live, in a running job: `slurm/ros2.sh ros2 topic echo /medusa_yellow0/sim/body_velocity --field x`.

## View the camera

```bash
ros2 run rqt_image_view rqt_image_view /medusa_yellow0/sensors/Camera/rgb/compressed
```

## Record the camera to an MP4

[Farol-Isaac-CLI](https://github.com/dsor-isr/Farol-Isaac-CLI) ships `scripts/record_camera_feed.sh`, which launches a scenario headless and records an `rgb8` image topic to `~/Videos/<timestamp>.mp4`:

```bash
scripts/record_camera_feed.sh scenario.json /medusa_yellow0/sensors/Camera/rgb --duration 20
```

It runs on Isaac Sim's own Python (`ISAAC_SIM_ROOT`, default `/isaacsim`), so it suits a development install; in the container, use `ros2 bag` instead.

## Drive a vessel from farol2

farol2's stack publishes `allocation/rpm_command` and reads the same `measurement/*` and `sim/*` topics from `auv_sim`, so point it at the namespace `medusa_yellow0` with simulation time enabled, and the Isaac vessel takes the place of `auv_sim`. The simulator does not start farol2 for you.

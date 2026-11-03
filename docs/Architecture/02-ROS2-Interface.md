# ROS 2 interface

Isaac Sim publishes ROS 2 Jazzy topics (`rmw_fastrtps_cpp`) through its bundled `rclpy`. Each vehicle gets a namespace: `<vessel name><index>`, where the vessel name is the last part of the extension name and the index is its position in the scenario's `vehicles` list. The first `dsor.vessels.medusa_yellow` is `/medusa_yellow0`, the second `/medusa_yellow1`.

```mermaid
flowchart LR
    subgraph sim["farol CLI process"]
        clock["SimClockPublisher"]
        bridge["VesselRosBridge<br/>node isaac_sim"]
        cams["Camera OmniGraph +<br/>JPEG publisher"]
        lidar["Lidar OmniGraph"]
    end
    clock -->|"/clock"| any
    bridge -->|"/medusa_yellow0/sim/*<br/>measurement/imu<br/>measurement/thruster_rpm"| any
    bridge -->|"/tf  world to medusa_yellow0/base_link"| any
    cams -->|"sensors/Camera/rgb, camera_info, rgb/compressed"| any
    lidar -->|"sensors/SolidStateLidar/point_cloud"| any
    any(("ROS 2<br/>network"))
    any -->|"allocation/rpm_command"| bridge
```

## Topics of one vessel (namespace `/medusa_yellow0`)

| Topic | Type | Direction | Notes |
| --- | --- | --- | --- |
| `/clock` | `rosgraph_msgs/Clock` | out | Simulation time. Run your nodes with `use_sim_time:=true` |
| `allocation/rpm_command` | `farol2_interfaces/ThrusterRPM` | **in** | One RPM per thruster, see below |
| `measurement/thruster_rpm` | `farol2_interfaces/ThrusterRPM` | out | Actual (lagged) RPM |
| `measurement/imu` | `sensor_msgs/Imu` | out | NED/FRD, no gravity, frame `medusa_yellow0/imu_link` |
| `sim/position` | `geometry_msgs/Vector3` | out | Ground truth, NED, meters |
| `sim/body_velocity` | `geometry_msgs/Vector3` | out | Linear velocity in the FRD body frame |
| `sim/orientation` | `geometry_msgs/Vector3` | out | Roll, pitch, yaw in **degrees** |
| `sim/orientation_rate` | `geometry_msgs/Vector3` | out | Degrees per second |
| `sim/body_acceleration` | `geometry_msgs/Vector3` | out | Differentiated from velocity |
| `sim/angular_acceleration` | `geometry_msgs/Vector3` | out | Differentiated |
| `/tf` | `tf2_msgs/TFMessage` | out | `world` to `medusa_yellow0/base_link` (not namespaced) |
| `sensors/Camera/rgb` | `sensor_msgs/Image` | out | Frame id `Camera` |
| `sensors/Camera/camera_info` | `sensor_msgs/CameraInfo` | out | |
| `sensors/Camera/rgb/compressed` | `sensor_msgs/CompressedImage` | out | JPEG, cheaper over Wi-Fi |
| `sensors/SolidStateLidar/point_cloud` | `sensor_msgs/PointCloud2` | out | Full scans |

The sensor topics come from the prims listed in the vessel's `sensors:camera`, `sensors:imu` and `sensors:lidar` relationships. A vessel with several cameras gets one set of topics per camera, named after the camera prim.

## Thruster order

`ThrusterRPM.rpm` must have exactly as many entries as the vessel has thrusters, otherwise the command is ignored with a warning. For the Medusa the order is farol2's `allocation.thrusters.frames`:

| Index | Thruster | Positive RPM pushes |
| --- | --- | --- |
| 0 | portside horizontal | forward |
| 1 | starboard horizontal | forward |
| 2 | portside vertical | down |
| 3 | starboard vertical | down |

Commands below 430 RPM in magnitude fall in the dead zone and produce no thrust.

## Coordinate conventions

Isaac Sim works in ENU world and FLU body frames. farol2 uses NED and FRD. The bridge converts every pose, velocity, acceleration and IMU reading before publishing, so consumers see exactly what `auv_sim` would produce.

```mermaid
flowchart LR
    enu["Isaac Sim<br/>ENU world, FLU body"] -->|"x, y, z -> y, x, -z<br/>body: x, -y, -z"| ned["ROS 2 / farol2<br/>NED world, FRD body"]
```

## farol2_interfaces

The `ThrusterRPM` message comes from farol2's `farol2_interfaces`, built in the image against Jazzy and exposed through `FAROL_ROS_OVERLAY` (default `/opt/farol/ros_overlay`). If the overlay is missing, the vessel still publishes everything else but logs a warning and skips both RPM topics.

On the **host**, the ros2 CLI needs the same message to publish commands, so build `farol2_interfaces` there too (see [ROS 2 workflows](../Examples/03-ROS2-Workflows.md)).

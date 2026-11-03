# Runtime and simulation loop

## What `farol launch` does

```mermaid
sequenceDiagram
    autonumber
    actor U as User
    participant C as farol CLI
    participant K as Isaac Sim (Kit)
    participant S as scenario.py
    participant R as SimulatorRuntime
    participant B as ROS 2 bridge
    U->>C: farol launch scenario.json [--headless] [--livestream]
    C->>K: SimulationApp(headless, extra_args)
    opt --livestream
        C->>K: enable omni.kit.livestream.app
    end
    C->>S: load_scenario_from_file()
    S->>K: find_extension(world), find_extension(vessel)
    S-->>C: ScenarioData + world/vessel repos
    C->>R: SimulatorRuntime(...)
    R->>K: enable dsor.isaac_water + ROS 2 / graph extensions
    R->>K: add world USD at /World
    loop each vehicle
        R->>K: add vessel USD at /World/Vessels/<id>
        R->>B: VesselRosBridge, camera graph, lidar graph
    end
    R->>K: warm-up (60+ updates, 2 s min)
    R->>K: world.reset()
    loop until window closed or SIGINT
        R->>K: world.step(render=True)
        R->>B: publish /clock, sim/*, IMU, /tf, RPM, camera JPEG
        B->>R: spin_once() applies allocation/rpm_command
    end
    R->>B: destroy nodes
    C->>K: close()
```

### Why the warm-up exists

The water extension compiles its Warp kernels on first use, which takes a few seconds. Until the kernels exist no buoyancy is applied and a vessel would fall through the surface. `SimulatorRuntime.start()` therefore runs at least 60 non-physics updates and at least 2 seconds before calling `world.reset()`.

## Per-step data flow

```mermaid
flowchart LR
    cmd[/"allocation/rpm_command<br/>(ThrusterRPM)"/] --> sub["VesselRosBridge<br/>subscription"]
    sub -->|"sets thruster:rpmCmd"| thr["thruster_script.py<br/>RPMThruster"]
    thr -->|"force along thrust axis"| physx["PhysX rigid body"]
    water["Isaac-Water<br/>waves + buoyancy + Fossen"] -->|"forces and torques"| physx
    physx --> state["pose, velocity, IMU"]
    state --> conv["ENU/FLU to NED/FRD<br/>conversion"]
    conv --> pubs[/"sim/*, measurement/imu,<br/>/tf, measurement/thruster_rpm"/]
    thr -->|"thruster:rpm (lagged)"| pubs
    render["RTX render products"] --> cam[/"sensors/Camera/rgb<br/>camera_info, rgb/compressed"/]
    render --> lid[/"sensors/SolidStateLidar/point_cloud"/]
    clock[/"/clock"/]
```

## Thruster model

`thruster_script.py` in the Medusa extension ports `auv_sim`'s model. Per update and per thruster:

1. Saturate the command to `[-rpm_max, rpm_max]` and zero it inside the dead zone `|rpm| < rpm_min`.
2. Apply the motor dynamics: a pure delay followed by one pole, discretized with the real elapsed time.
3. Saturate again.
4. Convert to thrust with `a*rpm^2 + b*|rpm| + c`, using separate coefficients for forward and reverse.
5. Apply the force along the thruster's local axis.

Defaults mirror the mred configuration: `rpm_min` 430, `rpm_max` 5000, pole 7.2115, delay 0.345 s. All are overridable per thruster through `thruster:*` USD attributes.

## Water

`dsor.isaac_water` simulates a square patch of ocean with an FFT (Phillips spectrum) on the GPU. Its tunables live as `water:*` attributes on the water surface prim:

| Attribute | Meaning |
| --- | --- |
| `water:size` | Side length of the patch in meters |
| `water:resolution` | FFT grid density, rounded up to a power of two |
| `water:wind_speed` | Wind speed in m/s |
| `water:wind_direction` | Wind direction in radians |
| `water:fetch` | Fetch distance in meters |
| `water:depth` | Water depth in meters |
| `water:enabled` | Simulate or freeze the surface |
| `water:wavesEnabled` | Turn the waves on or off |
| `water:waveVelocityEnabled` | Turn the wave velocity on or off |

Every rigid body in the stage gets buoyancy. A body that also has Fossen properties (the Medusa does) gets Fossen added mass, damping and thruster forces on top.

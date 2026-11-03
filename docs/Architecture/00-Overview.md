# Architecture overview

## Components

```mermaid
flowchart TB
    user([User or script])
    subgraph host["Host machine or HPC node"]
        scripts["tools/farol.sh<br/>tools/run_dev.sh"]
        sif[("farol-isaac.sif<br/>Apptainer image")]
        scripts -->|apptainer run / exec| sif
    end
    subgraph image["Inside the image"]
        entry["docker/farol<br/>entry point"]
        cli["farol CLI<br/>Farol-Isaac-CLI"]
        isaac["NVIDIA Isaac Sim 6.2<br/>Kit + PhysX + RTX"]
        subgraph exts["Isaac Sim extensions"]
            water["dsor.isaac_water<br/>waves, buoyancy, Fossen"]
            world["dsor.worlds.sample.*<br/>worlds"]
            vessel["dsor.vessels.medusa_yellow<br/>vessels"]
            ros2["isaacsim.ros2.bridge"]
        end
        overlay["farol2_interfaces<br/>ROS 2 overlay"]
        entry --> cli --> isaac
        isaac --- exts
        cli --> overlay
    end
    ros[["ROS 2 Jazzy network<br/>farol2 stack, ros2 CLI, rviz"]]
    client([WebRTC streaming client])
    user --> scripts
    sif --- image
    cli <-->|topics, DDS| ros
    isaac -.->|--livestream| client
```

## Repository dependencies

```mermaid
flowchart LR
    umbrella["Farol-Isaac<br/>(umbrella)"]
    cli["Farol-Isaac-CLI"]
    water["Isaac-Water"]
    medusa["Isaac-Vessel-Medusa"]
    worlds["Isaac-Worlds-Sample"]
    farol2["farol2<br/>(farol2_interfaces)"]
    umbrella -->|submodule| cli
    umbrella -->|submodule| water
    umbrella -->|submodule| medusa
    umbrella -->|submodule| worlds
    umbrella -->|submodule| farol2
    cli -.->|"enables at runtime"| water
    cli -.->|"loads USD from"| worlds
    cli -.->|"loads USD from"| medusa
    medusa -.->|"actuators rel read by"| water
```

The umbrella repo only pins versions. At image build time every submodule is copied to `/opt/farol/modules`, and every extension folder found under `modules/*/exts/*` and `modules/*/source/exts/*` is symlinked into `/opt/farol/extensions`, which is passed to Kit as an `--ext-folder`.

## Responsibilities

| Piece | Owns |
| --- | --- |
| **farol CLI** | Parsing the scenario, starting Kit, spawning vessels, the main loop, `/clock`, all ROS 2 publishers and subscribers |
| **Isaac-Water** | The ocean surface (FFT waves on the GPU via Warp), buoyancy of every rigid body, Fossen added mass, damping and thruster forces |
| **Medusa extension** | The vessel USD: meshes, physics, IMU, camera, lidar, thruster prims and the RPM thruster script |
| **World extensions** | A USD scene with a water surface prim and walls |
| **Isaac Sim** | Rendering, PhysX stepping, OmniGraph, the ROS 2 bridge extension (rclpy, camera and lidar helpers) |

## Extension discovery

An extension counts as a world or a vessel when its `config/extension.toml` has a farol section:

```toml
[farol]
type = "world"   # or "vessel"
```

The CLI reads that section to answer `farol world list` and `farol vessel list`, and to reject a scenario that uses a vessel as a world. The USD entry point is the first existing file out of `data/main.usd`, `data/main.usda`, `data/main.usdc`.

See [Runtime and simulation loop](01-Runtime.md) next.

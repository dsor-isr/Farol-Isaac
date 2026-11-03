# Farol Isaac

Marine-robotics simulation for DSOR's Medusa vessels on NVIDIA Isaac Sim, with a farol2-compatible ROS 2 interface.

```mermaid
flowchart LR
    s["scenario.json"] --> cli["farol CLI"]
    cli --> isaac["Isaac Sim"]
    water["Isaac-Water"] --> isaac
    world["World extension"] --> isaac
    vessel["Vessel extension"] --> isaac
    isaac <-->|"ROS 2 topics"| stack["farol2 stack / ros2 CLI"]
```

## Quick start

```bash
git clone --recurse-submodules git@github.com:dsor-isr/Farol-Isaac.git && cd Farol-Isaac
tools/build_sif.sh
tools/farol.sh launch --headless sample_scenarios/calm_medusa.json
```

On the ISR HPC cluster the GPUs are only reachable through SLURM, use the [`slurm/`](slurm/) scripts and the [HPC guide](docs/Examples/05-DSOR-HPC-SLURM.md).

## Documentation

Start at [docs/README.md](docs/README.md): [quickstart](docs/Examples/00-Quickstart.md), [scenarios](docs/Examples/01-Scenarios.md), [server setups](docs/Examples/02-Server-Setups.md), [ROS 2 workflows](docs/Examples/03-ROS2-Workflows.md), [HPC with SLURM](docs/Examples/05-DSOR-HPC-SLURM.md), [architecture](docs/Architecture/00-Overview.md).

## Repositories

[Farol-Isaac-CLI](https://github.com/dsor-isr/Farol-Isaac-CLI), [Isaac-Water](https://github.com/dsor-isr/Isaac-Water), [Isaac-Vessel-Medusa](https://github.com/dsor-isr/Isaac-Vessel-Medusa), [Isaac-Worlds-Sample](https://github.com/dsor-isr/Isaac-Worlds-Sample).

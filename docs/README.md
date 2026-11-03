# Farol Isaac documentation

Farol Isaac is a marine-robotics simulator built on NVIDIA Isaac Sim. It simulates DSOR's Medusa vessels in wavy water and exposes them to ROS 2 with the same topics as farol2's `auv_sim`, so a farol2 stack can drive the simulated vessel unchanged.

## Where to start

| I want to... | Read |
| --- | --- |
| Get a simulation running in five minutes | [Quickstart](Examples/00-Quickstart.md) |
| Copy a scenario file | [Scenario cookbook](Examples/01-Scenarios.md) |
| Set up a server (HPC, workstation, Docker) | [Server setups](Examples/02-Server-Setups.md) |
| Drive a vessel and read sensors over ROS 2 | [ROS 2 workflows](Examples/03-ROS2-Workflows.md) |
| Fix an error | [Troubleshooting](Examples/04-Troubleshooting.md) |
| Understand how the pieces fit | [Architecture overview](Architecture/00-Overview.md) |
| Understand what happens at launch and in each step | [Runtime and simulation loop](Architecture/01-Runtime.md) |
| Look up topics, frames and units | [ROS 2 interface](Architecture/02-ROS2-Interface.md) |
| Understand the image and launch scripts | [Container and tooling](Architecture/03-Container-And-Tooling.md) |
| Write my own world or vessel | [Writing extensions](Architecture/04-Writing-Extensions.md) |

Older pages: [Setup](Usage/00-Setup.md), [Basic usage](Usage/01-Basic-Usage.md), [Headless and streaming](Usage/02-Headless-And-Streaming.md), [Project structure](Development/00-Project-Structure.md), [Building an image](Development/01-Building-An-Image.md).

## The repositories

| Repository | Role |
| --- | --- |
| [Farol-Isaac](https://github.com/dsor-isr/Farol-Isaac) (this repo) | Umbrella: pins every module as a submodule, Dockerfile, launch scripts, docs |
| [Farol-Isaac-CLI](https://github.com/dsor-isr/Farol-Isaac-CLI) | The `farol` command, scenario loader, simulation loop and ROS 2 bridge |
| [Isaac-Water](https://github.com/dsor-isr/Isaac-Water) | Isaac Sim extension: GPU wave surface, buoyancy, Fossen dynamics |
| [Isaac-Vessel-Medusa](https://github.com/dsor-isr/Isaac-Vessel-Medusa) | Vessel extension: `dsor.vessels.medusa_yellow` |
| [Isaac-Worlds-Sample](https://github.com/dsor-isr/Isaac-Worlds-Sample) | World extensions: `contained_calm`, `contained_wavy` |
| farol2 (submodule) | Only `farol2_interfaces` is used here, for the `ThrusterRPM` message |

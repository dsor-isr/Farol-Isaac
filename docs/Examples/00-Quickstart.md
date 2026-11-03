# Quickstart

> On the ISR HPC cluster use [the SLURM guide](05-DSOR-HPC-SLURM.md) instead: GPUs are only available inside jobs.

Copy and paste from top to bottom. Assumes a Linux machine with an NVIDIA GPU and driver, Docker (to build once) and Apptainer. On the DSOR HPC cluster Apptainer is already installed.

## 1. Get the code

```bash
git clone --recurse-submodules git@github.com:dsor-isr/Farol-Isaac.git
cd Farol-Isaac
```

Forgot `--recurse-submodules`? Run `git submodule update --init --recursive`.

## 2. Build the image (once)

```bash
export FAROL_SIF=/scratch/$USER/farol-isaac/farol-isaac.sif   # default, change if you like
tools/build_sif.sh
```

This takes a while: it pulls the Isaac Sim base image. You need permission to use Docker. A prebuilt `.sif` can also be copied to `$FAROL_SIF`.

## 3. Check that it works

```bash
tools/farol.sh --help
tools/farol.sh world list
tools/farol.sh vessel list
```

You should see `dsor.worlds.sample.contained_calm`, `dsor.worlds.sample.contained_wavy` and `dsor.vessels.medusa_yellow`.

## 4. Run a simulation headless

```bash
tools/farol.sh launch --headless sample_scenarios/calm_medusa.json
```

The first start is slow (shader and Warp kernel compilation) and later ones are faster. Stop with `Ctrl+C`.

## 5. Watch it from your laptop

On the server:

```bash
export FAROL_PUBLIC_IP=<server address your laptop can reach>
tools/farol.sh launch --livestream sample_scenarios/wavy_medusa.json
```

The script prints the connection details:

```
User: alice (UID 1234)
Server:      <server address>
Signal port: 49334 (TCP)
Stream port: 48232 (UDP)
```

Open the [Isaac Sim WebRTC Streaming Client](https://docs.isaacsim.omniverse.nvidia.com/6.2.0/installation/download.html#isaac-sim-latest-release) on your laptop and enter those values. Add `--headless` as well if the server has no display; the stream still works.

## 6. See the vessel in ROS 2

In a second terminal on the same machine (ROS 2 Jazzy installed):

```bash
source /opt/ros/jazzy/setup.bash
ros2 topic list
ros2 topic echo /medusa_yellow0/sim/position
```

Next: [drive the vessel](03-ROS2-Workflows.md).

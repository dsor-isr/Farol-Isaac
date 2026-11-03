# Running on the DSOR HPC cluster (SLURM)

How to run Farol Isaac as a SLURM job on the ISR HPC cluster. The cluster facts below come from the [hpc-isr docs](https://github.com/hpc-isr/hpc-docs) as of November 2026; the cluster changes, so treat that repository as the authority and check it if something here no longer matches.

> **Tested on the DSOR HPC** (node `hpc-dsor`, NVIDIA L40S, Isaac Sim 6.2.0, 2026-11-03): the image build, `farol world list` and `vessel list`, a headless run, a streamed run, the ROS 2 install on `/scratch` and the simulator plus ROS 2 demo job and reading surge from its bag. **Not tested yet:** the job array, the dev editor job, building from a `docker save` or `podman save` archive, and attaching to a running job over SSH. Scripts follow the cluster's own Isaac Sim examples ([user guide: Isaac Sim](https://github.com/hpc-isr/hpc-docs/blob/main/docs/user-guide/08-isaac-sim.md), [example 7](https://github.com/hpc-isr/hpc-docs/tree/main/docs/slurm/examples/07-isaaclab-rl)). Report anything that breaks.

```mermaid
flowchart LR
    laptop(["Laptop<br/>streaming client"])
    subgraph cluster["HPC cluster"]
        login["hpc01<br/>login + sbatch"]
        slurm{{"SLURM"}}
        subgraph node["GPU node (hpc02 / hpc03 / group node)"]
            scratch[("/scratch<br/>local NVMe<br/>farol-isaac.sif")]
            job["farol.sh launch ..."]
            scratch --> job
        end
        nas[("/storage/anubis-nas/dsor<br/>group storage")]
    end
    laptop -->|ssh| login --> slurm --> node
    nas -.->|"rsync once per node"| scratch
    job -.->|"WebRTC: TCP 49100+uid%1000<br/>UDP 47998+uid%1000"| laptop
```

## What to know first

| Topic | Fact |
| --- | --- |
| Where you submit | `hpc01` |
| GPUs | Only inside a job. `nvidia-smi` fails over plain SSH, and `tmux` or `nohup` outside a job gets no GPU |
| `/scratch` | Local NVMe on **each node**, not shared. Files unused for 30 days are deleted. Quota 100 GiB soft, 200 GiB hard per node |
| Home | Shared, 200 GiB soft / 500 GiB hard. Keep caches and images out of it |
| Group storage | `/storage/anubis-nas/dsor`, shared by all nodes, slower than the cluster storage |
| Partitions | Do not pass `--partition` for normal work, SLURM chooses `<group>-<tier>,shared,scavenge` |
| Default wall time | 4 hours. Always pass `--time` |
| Longest job | Depends on your tier: high 1 day, medium 3 days, low 7 days |

The Farol scripts already match this layout: `/scratch/$USER/farol-isaac/` holds the SIF, Kit caches and shader caches, and the streaming ports are derived from your UID so users on one node do not collide.

> `--nodelist` takes any node: `hpc02`, `hpc03` or your group's node (for DSOR, `hpc-dsor`). The examples use `hpc02`.

## 1. Build the image on the cluster (no Docker needed)

Docker is not available on the cluster, but Apptainer is, and [`apptainer/farol-isaac.def`](../../apptainer/farol-isaac.def) is the same recipe as the Dockerfile written as an Apptainer definition file. It builds as a normal user inside a SLURM job:

```bash
# on hpc01
git clone --recurse-submodules git@github.com:dsor-isr/Farol-Isaac.git ~/Farol-Isaac
cd ~/Farol-Isaac
sbatch --nodelist=hpc02 slurm/build-sif.sbatch                       # run it from the repo root
tail -f farol-build-sif-hpc02-<jobid>.out
```

The job builds on the node's `/scratch` (the `warn rootless ... EPERM on setxattr` lines of a rootless build are hidden) (about four times the image size is needed while it runs), and 64 GB of memory: squashing the image into a SIF was killed by the out-of-memory killer with less (`mksquashfs` exit status 137), leaves `/scratch/$USER/farol-isaac/farol-isaac.sif` there, and publishes a copy to `/storage/anubis-nas/dsor/farol-isaac.sif`, which the run scripts copy to whichever node they land on. Use `NAS_SIF=` (empty) to skip publishing or another path to publish elsewhere (for example `/storage/shared` if the admins agree to host it for everyone). It follows the cluster's [`build-sif.sbatch`](https://github.com/hpc-isr/hpc-docs/blob/main/docs/user-guide/examples/build-sif.sbatch) and the [From a Dockerfile](https://github.com/hpc-isr/hpc-docs/blob/main/docs/user-guide/09-apptainer.md#from-a-dockerfile) advice.

> **Tested.** The definition builds on the cluster with 64 GB of memory and 16 CPUs (32 GB was not enough: `mksquashfs` was OOM-killed), and the base image pulls without a login. Keep `apptainer/farol-isaac.def` in step with `docker/Dockerfile`.

### Other ways to get the image

| You have | Do |
| --- | --- |
| Rootless Podman or Buildah on a workstation | `podman build -f docker/Dockerfile -t farol-isaac .` then `podman save --format docker-archive -o farol-isaac.tar farol-isaac`, and continue with the archive below. Podman reads the same Dockerfile |
| Docker on a workstation | `docker build -f docker/Dockerfile -t farol-isaac . && docker save farol-isaac -o farol-isaac.tar` |
| An archive | `scp farol-isaac.tar <you>@hpc01.isr.tecnico.ulisboa.pt:~/` then `sbatch slurm/build-sif-from-archive.sbatch ~/farol-isaac.tar` and delete the archive |
| A registry | Push the image to `ghcr.io` and build the SIF from `docker://ghcr.io/dsor-isr/...` with the cluster's `build-sif.sbatch` |

Apple Silicon and other ARM machines must build with `--platform linux/amd64`, the cluster is x86_64.

Each run job copies the SIF from the group storage to its node's `/scratch` once and reuses it.

## 2. Headless batch job

```bash
cd ~/Farol-Isaac
sbatch slurm/farol-headless.sbatch                                               # wavy_medusa.json
sbatch --export=ALL,SCENARIO=$HOME/my_scenario.json slurm/farol-headless.sbatch  # your own
squeue -u "$USER" -o '%i|%P|%T|%M|%l|%R'
tail -f farol-<jobid>.out
scancel <jobid>
```

[`slurm/farol-headless.sbatch`](../../slurm/farol-headless.sbatch) asks for 1 GPU, 16 cores, 64 GB and 2 hours. The first run on a node is slow: shader and Warp kernel compilation plus the one-time image copy.

## 3. Streamed session to your laptop

```bash
sbatch slurm/farol-stream.sbatch
cat farol-stream-<jobid>.out      # server, signal port, stream port
```

The output looks like:

```
User: alice (UID 20123)
Server:      10.x.x.x
Signal port: 49123 (TCP)
Stream port: 48121 (UDP)
```

[`slurm/farol-stream.sbatch`](../../slurm/farol-stream.sbatch) advertises the node's private address (`ens3`, as the cluster's own Isaac Sim scripts do). Connect with the [Isaac Sim WebRTC Streaming Client](https://docs.isaacsim.omniverse.nvidia.com/6.2.0/installation/download.html#isaac-sim-latest-release) from a laptop on the IST network or VPN. The ports are your own, derived from your UID. Stop with `scancel <jobid>` when done so the GPU is released.

## 4. ROS 2 on the cluster

The compute nodes have **no ROS 2**, and you cannot install system packages. Install it locally on your own `/scratch` instead: [`slurm/ros2-setup.sh`](../../slurm/ros2-setup.sh) builds an Apptainer image of `ros:jazzy-ros-base` (the same approach as the cluster's own [`build-sif.sbatch`](https://github.com/hpc-isr/hpc-docs/blob/main/docs/user-guide/examples/build-sif.sbatch)) and compiles `farol2_interfaces` inside it into `/scratch/$USER/farol_ws`. Nothing is installed outside `/scratch/$USER`.

```mermaid
flowchart LR
    subgraph node["One GPU node, one job"]
        sim["farol.sh launch<br/>(farol-isaac.sif)"]
        ros["slurm/ros2.sh<br/>(ros-jazzy.sif + farol_ws)"]
        sim <-->|"DDS over UDP, same ROS_DOMAIN_ID"| ros
    end
    scratch[("/scratch/$USER<br/>containers/ros-jazzy.sif<br/>farol_ws/")] --- ros
```

`/scratch` is local to each node, so the install must exist on the node where your job runs. Either do it ahead of time on a chosen node, or let the job do it (the demo script does):

```bash
cd ~/Farol-Isaac && git submodule update --init --recursive      # farol2 is needed
sbatch --nodelist=hpc02 slurm/setup-ros2.sbatch                  # one-off per node, a few minutes
```

### One job with the simulator and a ROS 2 client

The simulator and anything that talks to it must run **in the same job**, because ROS 2 traffic stays on the node and GPUs are only reachable inside jobs. This demo drives the vessel forward for 30 s and records a bag, then copies it to `~/farol-bags/<jobid>/`:

```bash
sbatch slurm/farol-ros-demo.sbatch
```

[`slurm/farol-ros-demo.sbatch`](../../slurm/farol-ros-demo.sbatch) uses a per-job `ROS_DOMAIN_ID` so two of your jobs on one node do not mix topics. `farol.sh` runs with `--cleanenv`, so variables for the simulator are passed as `APPTAINERENV_<NAME>`.

### Interactive commands in a running job

Open a shell on the node while your job runs (the cluster lets you in then) and use the wrapper:

```bash
squeue -u "$USER" -h -o '%N'                                   # which node?
ssh -J <you>@hpc01.isr.tecnico.ulisboa.pt <you>@<node>
cd ~/Farol-Isaac
ROS_DOMAIN_ID=<the job's domain> slurm/ros2.sh ros2 topic list
slurm/ros2.sh ros2 topic echo /medusa_yellow0/sim/position --once
```

The commands in [ROS 2 workflows](03-ROS2-Workflows.md) work the same way when prefixed with `slurm/ros2.sh`.

> **Tested** with `slurm/farol-ros-demo.sbatch`: the ROS 2 image and `farol2_interfaces` install on `/scratch`, the recorder in the ROS 2 container discovered the simulator's topics (so the two-container DDS link works with `FASTDDS_BUILTIN_TRANSPORTS=UDPv4`), and `ThrusterRPM` commands were published. The recorded bag shows the vessel accelerating to a steady surge of about 0.56 m/s with both horizontal thrusters at 1500 RPM (read with `slurm/bag-surge.py`). Not checked: the SSH attach below. The image pull needs outbound access to Docker Hub from the compute node.

## 5. Many scenarios in parallel (job array)

```bash
mkdir -p ~/scenarios && cp ~/Farol-Isaac/sample_scenarios/*.json ~/scenarios/
N=$(ls ~/scenarios/*.json | wc -l)
sbatch --array=0-$((N-1)) ~/Farol-Isaac/slurm/farol-sweep.sbatch
```

One GPU per task, one scenario file per task. Each task copies the image to its own node's `/scratch` on first use.

## 6. Developing extensions on a node

```bash
sbatch slurm/farol-dev.sbatch
```

This runs [`tools/run_dev.sh`](../../tools/run_dev.sh): the full editor, streamed, with `modules/` mounted live. Edit the files in `~/Farol-Isaac/modules/` from `hpc01`; Python changes hot-reload on the node because your home is shared.

## Etiquette

- Ask for what you use. Over-asking makes others wait.
- Stop streamed sessions with `scancel` when you leave.
- Only cancel job IDs you have checked are yours.
- Keep `/scratch` tidy: `du -sh /scratch/$USER` on the node.
- Do not put tokens or passwords in job scripts.

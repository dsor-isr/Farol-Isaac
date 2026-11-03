# Running on the DSOR HPC cluster (SLURM)

How to run Farol Isaac as a SLURM job on the ISR HPC cluster. The cluster facts below come from the [hpc-isr docs](https://github.com/hpc-isr/hpc-docs) as of November 2026; the cluster changes, so treat that repository as the authority and check it if something here no longer matches.

> **Not yet tested on the cluster.** The scripts follow the cluster's own Isaac Sim examples ([user guide: Isaac Sim](https://github.com/hpc-isr/hpc-docs/blob/main/docs/user-guide/08-isaac-sim.md), [example 7](https://github.com/hpc-isr/hpc-docs/tree/main/docs/slurm/examples/07-isaaclab-rl)) but have not been run there. Report anything that breaks.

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

## 1. Get the SIF onto the cluster

The image is defined by a Dockerfile, and Docker is not usable from SLURM jobs. Build it once on any machine with Docker (a workstation is fine, no GPU needed), then convert it on a compute node with a SLURM job:

```bash
# on a machine with Docker
git clone --recurse-submodules git@github.com:dsor-isr/Farol-Isaac.git
cd Farol-Isaac
docker build -f docker/Dockerfile -t farol-isaac .
docker save farol-isaac:latest -o farol-isaac.tar
scp farol-isaac.tar <you>@hpc01.isr.tecnico.ulisboa.pt:~/
```

```bash
# on hpc01
git clone --recurse-submodules git@github.com:dsor-isr/Farol-Isaac.git ~/Farol-Isaac
cd ~/Farol-Isaac
sbatch slurm/build-sif-from-archive.sbatch ~/farol-isaac.tar     # writes /storage/anubis-nas/dsor/farol-isaac.sif
rm ~/farol-isaac.tar                                              # the archive is large, keep your home quota free
```

The build job follows the cluster's [`build-sif.sbatch`](https://github.com/hpc-isr/hpc-docs/blob/main/docs/user-guide/examples/build-sif.sbatch): it works on the node's `/scratch` and cleans up after itself. Use `NAS_SIF=<path>` to write somewhere else (for example `/storage/shared` if the admins agree to host it for everyone).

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

## 4. Use the ROS 2 topics from a job

*Unverified: whether ROS 2 is installed on the compute nodes, check with the cluster admins.* ROS 2 traffic stays on the node running the job. To look at topics, open a shell on that node while your job runs. The cluster lets you in while you have a job there:

```bash
squeue -u "$USER" -h -o '%N'                  # which node?
ssh -J <you>@hpc01.isr.tecnico.ulisboa.pt <you>@<node>
# on the node:
source /opt/ros/jazzy/setup.bash              # only if ROS 2 is installed there; otherwise see below
ros2 topic list
```

Nodes do not let you install system packages. If ROS 2 is not on the node, run the consumer inside a container, or run your farol2 stack in the same job script, after the simulator starts:

```bash
# in the sbatch script, instead of exec
tools/farol.sh launch --headless "$SCENARIO" &
SIM=$!
sleep 90                                      # wait for warm-up
# ... start your own ROS 2 client here (same node, same user) ...
wait $SIM
```

Set a distinct `ROS_DOMAIN_ID` per user if several of you run on one node, in both the job and the client, otherwise your topics will mix. Note that `farol.sh` runs the container with `--cleanenv`, so the variable has to be passed through `APPTAINERENV_ROS_DOMAIN_ID`:

```bash
export APPTAINERENV_ROS_DOMAIN_ID=42
```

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

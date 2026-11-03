# SLURM job scripts

Ready-to-submit scripts for the ISR HPC cluster, where the GPUs can only be used through SLURM. Tested on the DSOR HPC (node `hpc-dsor`, L40S): `build-sif.sbatch`, `farol-headless`, `farol-stream`, `setup-ros2` / `ros2-setup.sh`, `farol-ros-demo`, `bag-surge.py`. Not tested yet: `build-sif-from-archive`, `farol-sweep`, `farol-dev`, and `ros2.sh` over SSH into a running job. Full walkthrough: [docs/Examples/05-DSOR-HPC-SLURM.md](../docs/Examples/05-DSOR-HPC-SLURM.md).

| Script | Use |
| --- | --- |
| `build-sif.sbatch` | Build the SIF on a node without Docker, from `apptainer/farol-isaac.def`, and publish it to the group storage |
| `build-sif-from-archive.sbatch` | Alternative: turn a `docker save` / `podman save` archive into the SIF |
| `farol-headless.sbatch` | One scenario, no window |
| `farol-stream.sbatch` | One scenario streamed to your laptop |
| `farol-dev.sbatch` | The Isaac Sim editor with live `modules/`, streamed |
| `farol-sweep.sbatch` | A job array, one scenario file per task |
| `setup-ros2.sbatch`, `ros2-setup.sh` | Install ROS 2 Jazzy + `farol2_interfaces` on a node's `/scratch` (the nodes have no ROS 2) |
| `ros2.sh` | Run any `ros2` command inside that install |
| `farol-ros-demo.sbatch` | Simulator, a thruster command and a bag recording in one job |

```bash
sbatch slurm/farol-headless.sbatch
```

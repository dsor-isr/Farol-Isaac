# SLURM job scripts

Ready-to-submit scripts for the ISR HPC cluster, where the GPUs can only be used through SLURM. Full walkthrough: [docs/Examples/05-DSOR-HPC-SLURM.md](../docs/Examples/05-DSOR-HPC-SLURM.md).

| Script | Use |
| --- | --- |
| `build-sif-from-archive.sbatch` | Turn a `docker save` archive into the SIF on the group storage |
| `farol-headless.sbatch` | One scenario, no window |
| `farol-stream.sbatch` | One scenario streamed to your laptop |
| `farol-dev.sbatch` | The Isaac Sim editor with live `modules/`, streamed |
| `farol-sweep.sbatch` | A job array, one scenario file per task |

```bash
sbatch slurm/farol-headless.sbatch
```

# Setup Guide

This is the guide you should follow if you want to develop *using* Farol Isaac.
This means that if you are looking to develop the simulator itself you should look into the *Development* folder documentation.

This guide is aimed at ubuntu environments, deviations from the standard installation may apply on other environments.

Development with the simulator is done from a containerized environment using apptainer which will handle all the dependencies for you.

## Requirements

> If you are running from the HPC cluster, these requirements will already be installed for you. Other requirements will be installed automatically by the apptainer container.

- Python 3
- Apptainer

## First time setup

To run the simulator you will need an apptainer image (a `.sif` file).

By default the scripts in `tools/` run `/scratch/$USER/farol-isaac/farol-isaac.sif`. To use a different image, set `FAROL_SIF`. An image outside `/scratch` (for example on network storage) is copied to `/scratch/$USER/farol-isaac/` automatically the first time a job runs on a node, and again whenever the image changes:

```bash
FAROL_SIF=/path/to/other.sif sbatch tools/farol.sh --help
```

If you do not have an image yet, refer to the [building an image](../Development/01-Building-An-Image.md) section for instructions on how to build it.

To launch farol from *outside* the container you can use the `farol.sh` script in the tools directory. This script will launch farol for you with the arguments provided.

### On the HPC cluster (Slurm)

GPUs on the cluster are only available inside Slurm jobs, so submit the scripts in `tools/` with `sbatch`. Anything after the script name is passed to it:

```bash
sbatch tools/farol.sh --help
```

The job's output goes to `farol-<jobid>.out` in the directory you submitted from. Follow it with `tail -f farol-<jobid>.out`, and check the job with `squeue -u $USER`. If you see the help message for the farol cli in that file, your setup is working correctly.

By default the jobs request 1 GPU, 16 CPUs, 64 GB of memory and 4 hours under the `dsor` account. Override any of these on the command line, for example `sbatch -t 8:00:00 --nodelist=hpc-dsor tools/farol.sh ...`. See the [cluster's Slurm guide](https://hpc-isr.github.io/hpc-docs/user-guide/04-slurm-basics.html) for details.

### Outside Slurm

On a machine without Slurm (or inside an `salloc`/`srun` allocation), run the scripts directly:

```bash
./tools/farol.sh --help
```

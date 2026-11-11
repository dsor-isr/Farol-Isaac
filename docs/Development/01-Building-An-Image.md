# Building an Image

The main output of building the image is a ".sif" file, which is the image format used by Apptainer. Still, we are allowed to build this .sif file through a Dockerfile, which is the standard format for defining Docker images.

To build an image you can use the `build_sif.sh` script in the tools folder, which takes in the following environment variables:

| Variable | Description | Default |
| --- | --- | --- |
| `FAROL_SIF` | The output SIF location | `/scratch/$USER/farol-isaac/farol-isaac.sif` |
| `ISAAC_SIM_VERSION` | Base Isaac Sim image tag | The Dockerfile's |
| `FAROL_IMAGE` | Docker image tag | `farol-isaac:latest` |

The script will build the Docker image and then convert it to a SIF file. The previous image, if any, is kept next to it as `farol-isaac.sif.prev`.

By default the result goes to your `/scratch` folder, where `tools/farol.sh` and `tools/run_dev.sh` look for it. If you build it somewhere else, point the run scripts at it with the same `FAROL_SIF` variable. An image outside `/scratch` is copied to the node's `/scratch` the first time a job runs there, and again whenever it is rebuilt.

Note that you will need permission to use docker on the machine you are building the image on. Docker is not available on the cluster nodes, so `build_sif.sh` cannot be run through `sbatch` or `srun`; it refuses to run inside a Slurm job. If you came here from the usage instructions, you can find prebuilt .sif files in the releases section.
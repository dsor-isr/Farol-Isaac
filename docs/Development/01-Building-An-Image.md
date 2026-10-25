# Building an Image

The main output of building the image is a ".sif" file, which is the image format used by Apptainer. Still, we are allowed to build this .sif file through a Dockerfile, which is the standard format for defining Docker images.

To build an image you can use the `build_sif.sh` script in the tools folder, which takes in the following environment variables:

| Variable | Description | Default |
| --- | --- | --- |
| `FAROL_SIF` | The output SIF location | `/scratch/$USER/farol-isaac/farol-isaac.sif` |
| `ISAAC_SIM_VERSION` | Base Isaac Sim image tag | The Dockerfile's |
| `FAROL_IMAGE` | Docker image tag | `farol-isaac:latest` |

The script will build the Docker image and then convert it to a SIF file.
Note that you will need permission to use docker on the machine you are building the image on. If you came here from the usage instructions, you can find prebuilt .sif files in the releases section.
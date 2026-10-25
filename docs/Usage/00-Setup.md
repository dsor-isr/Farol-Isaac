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

To run the simulator you will need an apptainer image. For now you will need to build this image yourself, refer to the [building an image](../Development/01-Building-An-Image.md) section for instructions on how to build the image.

You should have a file with the extension `.sif` in your working directory. This is the apptainer image that you will use to run the simulator.

After these steps you should be able to run the simulator cli from the container, to more easily launch from *outside* the container you can use the `farol.sh` script in the tools directory. This script will launch farol for you with the arguments provided.

To test if the finished setup is working, you can run the following command:

```bash
./tools/farol.sh --help
```

if you see the help message for the farol cli, then your setup is working correctly.

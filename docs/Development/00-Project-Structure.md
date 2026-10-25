# Project structure

The project is divided into a main repository, and various modules which are linked as submodules. The main repository serves as a way to pin the various submodules to a specific commit to ensure that every version on every module is compatible with the others. The main repository also contains the development tools and scripts to develop and package the project.

### Modules

- farol-isaac-cli: The command line interface for the simulator, which is used to launch and control the simulation. Also contains a library to interact with the simulator from python scripts.
- isaac-water: The Isaac Sim extension that drives the water simulation and the water physics. This extension is used by the simulator to simulate the water environment.
- isaac-vessel-xxx:
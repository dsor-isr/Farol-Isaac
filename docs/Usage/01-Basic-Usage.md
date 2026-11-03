# Basic Usage

This section will guide you through the basic usage of the Farol Isaac simulator.

### Basics

The simulator is run from the command line interface (CLI) and can be launched from the container or from outside the container using the `farol.sh` script in the tools directory.

There are 3 main concepts you should be aware of when using the simulator:
- Worlds: are the environments you will be deploying you vessels into.
- Vessels: are the agents that will be deployed into the worlds.
- Scenarios: a definition file that references a world and a set of vessels to be deployed into that world, as well as any configuration parameters for the simulation.

Worlds and vessels are provided to you through Isaac Sim extensions, if you are not developing your own worlds or vessels you will not need to worry about them, you will only need to reference them in the scenario definition file by their package name.

Scenarios are defined in a json file, here is an example of a scenario definition file:

```json
{
        "world": "dsor.worlds.sample.contained_calm",
        "vehicles": [
                {
                        "vessel": "dsor.vessels.medusa_yellow"
                }
        ]
}
```

to launch a simulation using this scenario you would run the following command:

```bash
farol launch "<path_to_scenario_file>"
```

See the [scenario cookbook](../Examples/01-Scenarios.md) for more scenarios, and [`farol world list`](../Examples/01-Scenarios.md#check-a-scenario-before-a-long-run) to see the available worlds.

> Remember that if you are running this command from outside the container you will need to use the `farol.sh` script in the tools directory instead of calling `farol` directly.
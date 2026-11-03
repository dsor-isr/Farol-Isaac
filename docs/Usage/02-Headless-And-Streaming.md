# Remote Development

By default Isaac Sim launches a GUI window that allows you to visualize the simulation. However, this is not always possible if you are running the simulator in a remote machine, such as a HPC cluster. In this case you will need to use the simulator in headless mode, which means that the GUI window will not be launched and you will only be able to interact with the simulator through the command line interface (CLI).

> This does not mean that rendering is fully disabled, as the camera sensors for example will still be able to render images and publish to topics, but you will not have a viewport in headless mode.

To launch headless you will need to use the `--headless` flag when launching the simulator, for example:

```bash
tools/farol.sh launch "<path_to_scenario_file>" --headless
```

### Streaming

Sometimes you will want to visualize the simulation with a viewport even if running on a remote machine, in this case you will need to use the official streaming solution provided by NVIDIA, which is [Isaac Sim WebRTC Streaming Client](https://docs.isaacsim.omniverse.nvidia.com/6.2.0/installation/download.html#isaac-sim-latest-release).

To enable streaming when you launch the simulator you will need to use the `--livestream` flag, for example:

```bash
tools/farol.sh launch "<path_to_scenario_file>" --livestream
```

You will see the following message in the terminal:

```
User: <Your machine username>
Server:  <Your machine IP address>
Signal port: <Signal port> (TCP)
Stream port: <Stream port> (UDP)
```

When opening the streaming client on your local machine you will need to fill in the connection details with the information provided by the simulator.

After pressing connect if the connection is successful you will be able to visualize the simulation in your local machine.

#### Troubleshooting Streaming Connection

If the client fails to connect you will see a black screen, to go back to the connection details, click on the "reload" button inside the "Connection" menu at the top left corner of the client window.

Start by restarting the simulator and the client, if the problem persists check that the signal and stream ports are open in your remote machine. If you are running the simulator in our HPC cluster the port range needed should already be open, but if you are running in a different remote machine you will need to check with your system administrator.

> On the ISR HPC cluster, run this through SLURM: see [Running on the DSOR HPC cluster](../Examples/05-DSOR-HPC-SLURM.md).

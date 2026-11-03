# Container and tooling

## Build pipeline

```mermaid
flowchart LR
    subgraph repo["Farol-Isaac checkout"]
        mods["modules/*<br/>(submodules)"]
        df["docker/Dockerfile"]
    end
    ros["ros:jazzy-ros-base<br/>stage 1: colcon build<br/>farol2_interfaces"]
    base["nvcr.io/nvidia/isaac-sim:6.2.0<br/>stage 2"]
    docker[("Docker image<br/>farol-isaac:latest")]
    sif[("/scratch/$USER/farol-isaac/<br/>farol-isaac.sif")]
    mods --> df
    df --> ros --> base --> docker
    docker -->|"apptainer build<br/>docker-daemon://"| sif
```

Without Docker, `apptainer/farol-isaac.def` is the same recipe as an Apptainer definition file, built by `slurm/build-sif.sbatch` (see the [HPC guide](../Examples/05-DSOR-HPC-SLURM.md#1-build-the-image-on-the-cluster-no-docker-needed)). Keep it in step with the Dockerfile.

`tools/build_sif.sh` runs both steps, refuses to start if a submodule is empty, and keeps the previous SIF as `farol-isaac.sif.prev`.

What the Dockerfile puts in the image:

| Path | Content |
| --- | --- |
| `/opt/farol/modules` | Copy of every submodule |
| `/opt/farol/extensions` | Symlinks to every extension folder, handed to Kit via `--ext-folder` |
| `/opt/farol/ros_overlay` | `farol2_interfaces` built for Jazzy |
| `/opt/farol/bin/farol` | The entry point (`docker/farol`) |

The CLI is installed into Isaac Sim's own Python with `--no-deps`, because the base image already ships Isaac Sim, `pxr` and numpy and `usd-core` would shadow Kit's `pxr`.

## Launch flow with Apptainer

```mermaid
flowchart TB
    run["tools/farol.sh args"] --> common["common.sh: prepare_launch"]
    common --> ports["compute_ports<br/>signal 49100+uid%1000<br/>stream 47998+uid%1000"]
    common --> scratch["require_scratch / require_sif"]
    common --> binds["prepare_state_binds<br/>.cache, .nv, .nvidia-omniverse,<br/>.local/share/ov, .config/omniverse<br/>to /scratch/$USER/farol-isaac/user-state"]
    common --> ngx["prepare_ngx_bind<br/>libnvidia-ngx for DLSS"]
    common --> env["env: ACCEPT_EULA, FAROL_DATA_DIR,<br/>PYTHONPYCACHEPREFIX, CUDA_VISIBLE_DEVICES"]
    ports & scratch & binds & ngx & env --> exec["apptainer run --nv --cleanenv<br/>--no-mount cwd --home $HOME"]
    exec --> entry["docker/farol: ROS env + overlay"]
    entry --> py["isaac-sim/python.sh -c 'from cli import main'"]
```

### Scripts

| Script | Purpose |
| --- | --- |
| `tools/build_sif.sh` | Build the Docker image and convert to a SIF |
| `tools/farol.sh [-v] ARGS...` | Run the baked-in `farol` CLI. Files you pass are mounted automatically |
| `tools/run_dev.sh [kit args]` | Run the Isaac Sim editor streamed over WebRTC, with `modules/` bind-mounted over the baked ones for live editing |
| `tools/dev_startup.py` | Kit startup script used by `run_dev.sh`: registers module extension folders and enables every extension |
| `tools/common.sh` | Shared helpers (sourced, not executed) |

### Environment variables

| Variable | Used by | Default | Meaning |
| --- | --- | --- | --- |
| `FAROL_SIF` | scripts | `/scratch/$USER/farol-isaac/farol-isaac.sif` | SIF to build or run |
| `FAROL_PUBLIC_IP` | `farol.sh`, `run_dev.sh` | `100.68.8.71` | Address advertised to the streaming client. **Set this to your server's address** |
| `ISAAC_SIM_VERSION` | `build_sif.sh` | `6.2.0` | Base image tag |
| `FAROL_IMAGE` | `build_sif.sh` | `farol-isaac:latest` | Docker tag |
| `FAROL_DATA_DIR` | `docker/farol` | `~/.cache/farol-isaac` (scripts: `/scratch/$USER/farol-isaac/data`) | Kit's portable root: data, cache, logs |
| `FAROL_KIT_ARGS` | CLI | empty | Extra Kit arguments |
| `FAROL_ROS_OVERLAY` | image | `/opt/farol/ros_overlay` | Install prefix of `farol2_interfaces` |
| `CUDA_VISIBLE_DEVICES` | scripts | unset | Forwarded into the container to pick a GPU |

### Streaming ports

Each user gets their own pair so several people can stream from one server: signal port `49100 + (UID mod 1000)` over TCP, stream port `47998 + (UID mod 1000)` over UDP. The script prints them before every launch.

### Dev loop

```mermaid
flowchart LR
    edit["Edit modules/** on the host"] -->|"bind mount"| kit["Kit in run_dev.sh"]
    kit -->|"hot reload of Python"| edit
    toml["Edit extension.toml"] -->|"disable and re-enable<br/>in Extension Manager"| kit
```

# Troubleshooting

| Symptom | Cause and fix |
| --- | --- |
| `ERROR: /scratch is not mounted.` | The scripts require `/scratch` to be a mount point. On your own machine make it one (`sudo mount --bind /data/scratch /scratch`) or edit `SCRATCH_DIR` in `tools/common.sh` |
| `Cannot read .../farol-isaac.sif (build it with tools/build_sif.sh)` | No image yet, or `FAROL_SIF` points elsewhere. See the [quickstart](00-Quickstart.md). On HPC, each node needs its own copy in `/scratch`: the scripts in `slurm/` do that |
| `<module> is empty. Run: git submodule update --init --recursive` | Cloned without submodules |
| `Extension '...' not found in the extension search path.` | Wrong name in the scenario. Run `farol world list` and `farol vessel list` |
| `Extension '...' is not a world extension, its TOML needs a [farol] section` | The name is a vessel used as a world (or the reverse), or the extension lacks `[farol] type` |
| `Required extension 'dsor.isaac_water' is not installed.` | The water module is not in the extension path. Use the image, or run `Isaac-Water/tools/symlink-extension.sh` |
| Vessel sinks or falls through the water | Isaac-Water is not active or its Warp kernels did not compile. Run with `-v` and look for `dsor.isaac_water` errors |
| No `allocation/rpm_command` effect, warning about `farol2_interfaces` | Overlay missing: check `FAROL_ROS_OVERLAY` and that the image built the overlay stage |
| `Vessel ... got N RPM commands for M thrusters` | Array length must equal the thruster count (4 for the Medusa) |
| `ros2 topic list` shows nothing | Different host or Docker without `--network host`; different `ROS_DOMAIN_ID`; `farol.sh` uses `--cleanenv`, pass variables as `APPTAINERENV_<NAME>` |
| Black screen in the streaming client | Click *reload* in the *Connection* menu, restart the client, and check that the signal (TCP) and stream (UDP) ports are open. `FAROL_PUBLIC_IP` must be reachable from the laptop. Streaming needs `--livestream`, not only `--headless` |
| `Failed to create NGX context` (DLSS) | The host has no `libnvidia-ngx.so.1`; `common.sh` warns about it |
| `Failed to initialize NVML` / no GPU | You are outside a job on a SLURM cluster. Submit with `sbatch --gres=gpu:1` |
| `Disk quota exceeded` | Kit caches fill the quota. Check `du -sh /scratch/$USER`; on HPC, `/scratch` is 100 GiB soft per node |
| First start takes minutes | Shader and Warp kernel compilation. The caches in `$FAROL_DATA_DIR` make later starts faster |
| Quiet terminal | Kit logs are hidden. Add `-v`: `tools/farol.sh -v launch ...` |
| Stopped with Ctrl+C but processes linger | Check `nvidia-smi` for leftovers. On SLURM use `scancel` |

## Messages seen in a healthy start

| Message | Meaning |
| --- | --- |
| `warn rootless{...} ignoring (usually) harmless EPERM on setxattr` | Rootless image build. Harmless, the `slurm/build-sif*.sbatch` scripts hide it |
| `File already exists in database: grpc/health/v1/health.proto`, `Possible version incompatibility ... carb::ujitso::IFactory` | Isaac Sim start-up noise |
| `[Optix] [DISKCACHE] Could not open database file: /var/tmp/OptixCache_<user>/...` | OptiX could not open its cache in `/var/tmp`. `tools/common.sh` now sets `OPTIX_CACHE_PATH` to `/scratch/$USER/farol-isaac/optix-cache`, pull the latest scripts |

## Known start-up errors

Seen on every start on the DSOR HPC (L40S, Isaac Sim 6.2.0). The simulation is correct afterwards (the ROS demo bag shows the vessel accelerating smoothly to its steady surge).

- `PhysX error: PxRigidBody::getLinearVelocity() not allowed while simulation is running` (sometimes also `getAngularVelocity`), `Concurrent API write call ... during fetchResults`, `Leaving getLinearVelocity on thread ...`: 3 or 4 lines, **once at start-up, never again**. They only appear when a vessel is spawned (an empty world gives none). Turning off, one at a time, the camera and lidar ROS graphs, the IMU, the ROS bridge (its per-step reads and the whole bridge), the CLI's initial pose and velocity, Isaac-Water's per-step forces and its physics view, and the Medusa's thruster scripts did not remove them. So the trigger is the Medusa asset's own physics setup or Isaac Sim itself, not Farol code. Single-factor tests cannot rule out two independent sources. Treat as harmless unless the count grows during a run (`grep -c "PhysX error" farol-<jobid>.out`).
- `LidarCore::updateParams() -- invalid parameters ... maxFireTime 99000000 is greater than patternFiringRateHz converted to nanoseconds 27777`: comes from the Medusa's solid-state lidar starting up (it disappears when the lidar ROS graph is off). The lidar prim references the **Isaac Sim 5.1** `Example_Solid_State.usda` from NVIDIA's asset server while the image runs 6.2, which is the likely cause.

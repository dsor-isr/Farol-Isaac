# Farol Isaac

## What this is
Marine-vehicle simulator built on NVIDIA Isaac Sim: a `farol` CLI loads a *world* and one or more *vessels* (both Kit extensions) from a scenario JSON, simulates water + hydrodynamics, and exposes each vessel over ROS 2 with the same topics/conventions as farol2's `auv_sim`. This repo is a thin superproject: it pins five git submodules and holds the container/launch tooling. It ships as a Docker image converted to an Apptainer SIF and runs on an HPC node (headless, optional WebRTC stream). Simulation only — no real-hardware code lives outside `modules/farol2`.

## Tech stack
- Isaac Sim 6.2.0 container (`docker/Dockerfile:18`), Kit Python 3.12, Warp 1.17, PhysX (CPU, TGS, 60 Hz)
- ROS 2 Jazzy bundled inside Isaac Sim (`rclpy`), RMW `rmw_fastrtps_cpp`; no DDS XML profile
- `farol2_interfaces` (ament_cmake) built in a `ros:jazzy-ros-base` stage and overlaid at `/opt/farol/ros_overlay`
- CLI: Python, `click`; packaging via `pyproject.toml` (the image installs it with `--no-deps`, so its dependency pins are not what runs)
- Bash tooling, Apptainer, Slurm. No CI, no linter config, no tests outside `modules/farol2`

## Workspace setup
```bash
git submodule update --init --recursive
tools/build_sif.sh        # needs docker group access; writes /scratch/$USER/farol-isaac/farol-isaac.sif
export FAROL_SIF=/path/to/farol-isaac.sif   # if the SIF lives elsewhere
```
- There is no colcon workspace for the simulator; nothing to `source`. Never source the overlay's setup scripts (`docker/farol:25-28`).
- farol2 (only if you need the control stack): `rosdep install --from-paths modules/farol2 --ignore-src -r -y`, then `colcon build --packages-select <pkg>` / `colcon test --packages-select <pkg>` in a Jazzy environment with build dirs under `/scratch/$USER`.
- HPC: `/home` is a slow network drive (source only); put builds, caches and logs under `/scratch/$USER/`. GPU needs a Slurm job (`--partition=dsor-shard --gres=shard:1`).

## Commands
```bash
tools/farol.sh --help                       # farol CLI inside the SIF
tools/farol.sh world list                   # ~5 s, no GPU needed
tools/farol.sh vessel list
tools/farol.sh [-v] launch --headless sample_scenarios/calm_medusa.json
tools/farol.sh launch --livestream <scenario.json>     # WebRTC; flag is --livestream, not --streaming
tools/run_dev.sh                            # Isaac Sim editor with repo modules/ live-mounted (hot reload)
bash -n tools/*.sh docker/farol             # only static check available
```
- Build: `tools/build_sif.sh` (docker build + `apptainer build`). No test, lint, format or typecheck commands exist.
- Headless run in a batch job: wrap `tools/farol.sh launch --headless …` in `sbatch`; stop with SIGINT (exits in ~2 s).
- App boot is ~60 s before any scenario validation happens.

## Architecture
- `docker/Dockerfile`, `docker/farol` — image and its entry point (sets ROS env, `FAROL_KIT_ARGS`, runs `cli:main`).
- `tools/common.sh` (shared launch prep), `farol.sh` (run CLI), `run_dev.sh` + `dev_startup.py` (editor), `build_sif.sh`.
- `modules/farol-isaac-cli` — `cli/__init__.py` (click commands, main loop), `lib/app.py` (Kit startup), `lib/scenario.py` (JSON → `ScenarioData`), `lib/runtime.py` (`SimulatorRuntime`: spawn, warm-up, step), `lib/ros_bridge.py` (clock + per-vessel rclpy node, ENU→NED), `lib/ros_sensors.py` (camera/lidar OmniGraph + JPEG publisher), `lib/extension.py` (extension lookup).
- `modules/isaac-water/exts/dsor.isaac_water` — `extension.py` (stage scan, physics-step hook), `deformer.py` (FFT ocean surface → Fabric mesh), `hydro.py` (batched buoyancy + Fossen wrench), `buoyancy.py`/`fossen.py` (USD schema, hull/thruster discovery), `kernels/*.py` (Warp).
- `modules/isaac-vessel-medusa/.../data` — `main.usda` (vessel root, rels, Fossen params, sensors), `thruster_script.py` (per-thruster `BehaviorScript`), binary `configuration/*.usd`.
- `modules/isaac-worlds-sample` — two world extensions (binary `main.usd`).
- `modules/farol2` — the ROS 2 control stack; only `farol2_interfaces` goes into the image (`.dockerignore`).

Step flow (`lib/runtime.py:117-128`): `World.step(render=True)` → Kit update runs thruster scripts (write `physxForce:force`, `thruster:rpm`) and the water FFT → PhysX step callback applies buoyancy/Fossen wrench → bridge publishes `/clock`, spins one ROS callback per vessel, publishes state.

## Physics model
- Forces on a vessel: PhysX gravity + contacts; thruster force via `PhysxForceAPI` (written by the thruster scripts); one extra wrench per step from `dsor.isaac_water` = mesh buoyancy + Fossen correction (added mass, Coriolis, linear + quadratic damping).
- PhysX has scalar mass, so added mass is a correction: `kernels/fossen.py` re-solves the 6-DOF equation and applies the difference. It only knows thrusters, buoyancy and gravity (hard-coded 9.81, ρ = 1025); contact forces act on the dry mass.
- Not modelled: wind force, current, wave-making damping, diffraction. `water:wind_speed|wind_direction|fetch|depth` only shape the wave spectrum.
- Waves: JONSWAP + Donelan–Banner spreading, deep-water dispersion, fixed random seed (same sea every run). Wave forcing reaches the hull through the hydrostatic integral on the moving surface and through drag on the orbital velocity sampled at the centre of mass.
- Fossen coefficients are farol2 `mred` values, partly edited (see ANALYSIS.md PH9); inertia is computed by PhysX from colliders, not taken from farol2.
- Known-wrong today (ANALYSIS.md PH1–PH5): wave height is 2× the spectrum, waves travel opposite to `water:wind_direction`, directions near ±π lose half the energy, fetch is uncapped (the "wavy" world has Hs ≈ 0.8 m at 1 m/s wind), heave is lightly damped and roll/pitch are pinned by damping of 3000. Don't tune controllers against wave response until these are fixed.
- Physics runs on CPU PhysX with Warp kernels on the GPU. `hydro.py` follows the physics device, but `lib/ros_bridge.py` breaks under GPU dynamics (CUDA tensors into NumPy), and CPU/GPU dynamics parity is unverified.
- Kernel checks can run without Kit: `/isaac-sim/python.sh` inside the SIF with `kernels/` on `sys.path` (the FFT needs CUDA, so use a Slurm shard).

## Sim vs real
**Never launch real-hardware configurations. Agents only build, run unit tests, and edit code.**
- Everything outside `modules/farol2` is simulation-only. Real-vehicle bringup is `modules/farol2/farol2_bringup/launch/start_vehicle_real.launch.py` — do not run it.
- With Isaac, run farol2 via `start_farol2.launch.py use_sim_time:=true`; `start_vehicle_sim.launch.py` also starts farol2's own `/clock` and `auv_sim`, which conflict with Isaac.
- Isaac always publishes `/clock`; there is no wall-time mode.

## Node graph summary
Namespace `<ns>` = last component of the vessel extension name + index, e.g. `/medusa_yellow0` (`lib/scenario.py:64-67`).
- `/farol_isaac_clock` → `/clock` (`rosgraph_msgs/Clock`)
- `/<ns>/isaac_sim`: sub `allocation/rpm_command` (`farol2_interfaces/ThrusterRPM`); pub `measurement/imu` (`sensor_msgs/Imu`), `measurement/thruster_rpm` (`ThrusterRPM`), `sim/{position,body_velocity,orientation,orientation_rate,body_acceleration,angular_acceleration}` (`geometry_msgs/Vector3`), `/tf`
- OmniGraph helpers: `sensors/<Cam>/rgb` (`Image`), `sensors/<Cam>/camera_info`, `sensors/<Lidar>/point_cloud` (`PointCloud2`)
- `/<ns>/camera_compressed_publisher` → `sensors/<Cam>/rgb/compressed` (`CompressedImage`, only while subscribed)
- No services, actions, parameters, lifecycle or composable nodes. One publish per sim step (60 Hz sim time).

## Frames
- Only `world → <ns>/base_link` is broadcast (dynamic, `/tf`). No static TF, no sensor frames, no URDF in the simulator.
- Isaac is ENU world / FLU body; everything published is NED / FRD (`lib/ros_bridge.py:42-44`). Isaac +X = East, so zero scenario orientation is NED yaw 90°.
- `sim/orientation` and `sim/orientation_rate` are in degrees; IMU is rad, gravity removed.
- IMU `frame_id` is `<ns>/imu_link`; camera/lidar `frame_id` is the bare prim name.

## Conventions
- QoS: every publisher/subscriber is default reliable + volatile; depth 10 for data, 100 for `/tf`, 1 for the RPM subscription.
- Time: stamps come from `World.current_time` passed into `publish(sim_time)`; never use wall time for message stamps. Wall time (`time.monotonic`) is only for warm-up.
- No ROS parameters: configuration lives in USD attributes/relationships on the vessel root (`actuators`, `sensors:imu|camera|lidar`, `fossen:*`, `thruster:*`, `water:*`) and in the scenario JSON.
- `isaacsim.*`, `omni.*`, `rclpy` and message imports go inside functions: they only work after the Kit app exists and `isaacsim.ros2.bridge` is enabled.
- Worlds/vessels are Kit extensions with `[farol] type = "world"|"vessel"` in `extension.toml` and a `data/main.usd[a|c]` entry point.
- User-facing status uses `print`; `logging` warnings are not shown without `-v`.
- Bash scripts: `set -Eeuo pipefail`, arrays for argument lists, `printf '%q '` when passing Kit args through `FAROL_KIT_ARGS`.

## Gotchas
- `actuators` rel order on the vessel root must equal farol2's `allocation.thrusters.frames` order; `rpm[i]` drives target `i`. Medusa has 4 thrusters (matches farol2 `mred`, not `myellow`'s 6); wrong-length commands are dropped.
- Every `UsdGeom.Mesh` under a rigid body is hull for buoyancy. Deactivate (`active = false`) collision/duplicate meshes; meshes must be closed with outward normals.
- Fossen params are read from `fossen:*` attributes on the rigid-body prim; `fossen:restoring:*` exist but are not used.
- Only the first enabled water surface is used for physics.
- A vessel spawns at the scenario `position` (default z = 0), not at its floating draft: expect a heave transient of tens of seconds. Medusa floats with its origin about 0.16 m below the surface.
- The "calm" world is wind 0.001 m/s with the FFT still running; `water:wavesEnabled = false` is the real off switch.
- A change to wave amplitude or direction changes what every scenario looks like: re-check the sample worlds' `water:*` values (binary USD, edit in the editor).
- Thruster scripts and the water surface advance on Kit *updates*, not physics steps: `step(render=False)` freezes them and PhysX rejects the hydro forces.
- Scenario `orientation` is roll/pitch/yaw in radians (ENU); `position`/velocities are ENU world metres.
- `tools/*.sh` run Apptainer with `--cleanenv`: host env (including `ROS_DOMAIN_ID`) does not reach the simulator; it is always on domain 0.
- Default SIF path is `/scratch/$USER/farol-isaac/farol-isaac.sif`; streaming ports derive from `uid % 1000`; `FAROL_PUBLIC_IP` defaults to one specific host.
- The vessel lidar references a remote S3 asset (`main.usda:448`), so loading the vessel needs network access.
- Camera/lidar messages are stamped by Isaac's OmniGraph helpers, not by `lib/ros_bridge.py`; don't assume they share the bridge's stamp source.
- `.usd` files are binary; only `main.usda` is diffable. Don't hand-edit binary USD.
- Isaac writes shader caches into the launch directory (`.gitignore`).

## Do / Don't
- Do run anything GPU-related through Slurm on a shard and keep outputs under `/scratch/$USER`.
- Do bind `modules/` over `/opt/farol/modules` (as `tools/run_dev.sh` does) to test changes without rebuilding the SIF.
- Do keep `docker/farol`, `tools/run_dev.sh` and `scripts/record_camera_feed.sh` ROS environment blocks in sync.
- Do commit inside the submodule first, then bump the pointer in this repo.
- Don't add wall-clock sleeps or `time.time()` stamps to simulation or bridge code.
- Don't import `isaacsim`/`omni`/`rclpy` at module top level in `lib/` files that are imported before the app starts (`lib/app.py`, `lib/extension.py`, `lib/scenario.py`).
- Don't source ROS setup files inside the container or add a system ROS install to the image.
- Don't run `python -m compileall` or tests from `/home`; they litter `__pycache__` into the submodules.
- Don't add a force to a vessel outside the hydro step without also telling `kernels/fossen.py` about it; the added-mass correction assumes it knows every non-contact force.
- Don't hand-copy vehicle coefficients between farol2 `sim.yaml` and the vessel USD without noting which is the source.
- Don't change topic names, units or frame conventions without checking `modules/farol2/farol2_sim/src/auv_sim.cpp`, which they mirror.

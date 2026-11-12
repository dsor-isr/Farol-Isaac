# Codebase Analysis — Farol Isaac — 2026-11-11

Path shorthands used below:
`CLI/` = `modules/farol-isaac-cli/`, `WATER/` = `modules/isaac-water/exts/dsor.isaac_water/omni/dsor/isaac_water/`,
`MEDUSA/` = `modules/isaac-vessel-medusa/source/exts/dsor.vessels.medusa_yellow/data/`, `F2/` = `modules/farol2/`.

## Executive summary

- The simulator runs: both sample scenarios and a two-vessel scenario boot headless, the vessel floats, thrusters respond with the right signs for farol2's `mred` allocation, and SIGINT shuts down cleanly in about 2 s. Code is small (≈4.2 k lines outside farol2), readable and well commented.
- There are **no tests, no CI and no lint configuration** for anything outside `modules/farol2`. Every finding marked Confirmed below was reproduced by ad-hoc probes written for this review.
- **A NaN RPM command drives a thruster to full forward thrust** (B1). The clamp in `thruster_script.py` turns NaN into `+rpmMax`. Reproduced: one NaN on `rpm[0]` took the vessel from rest to 5000 RPM and a 46 °/s spin.
- **There is no command watchdog** (SAF-1): five seconds after the last `rpm_command` the thrusters were still at 2000 RPM. This matches farol2's `auv_sim`, so neither simulator can reveal stale-command behaviour.
- **The Medusa vessel is not a drop-in replacement for `auv_sim`**, contrary to the bridge docstring (B4, B5): the ROS namespace is `medusa_yellow0` while farol2 uses `myellow0`/`mred0`; farol2's `myellow` config sends 6 RPMs and the Isaac vessel has 4 thrusters, so every command is dropped with no visible message; and GNSS, depth and DVL topics are not published at all.
- **Sensor data is partly unusable**: camera stamps advance at exactly twice the `/clock` rate (B2), the lidar never publishes (B3), and camera/lidar frame ids are unprefixed with no TF (B10).
- **All users share ROS domain 0** (S1): the launch scripts strip the environment, so two people simulating on the same node get each other's `/clock` and thruster commands.
- Failed launches exit with status 0 after a ~60 s boot (B7), so scripts cannot detect them.
- **The wave model is wrong in three measurable ways** (PH1–PH4): waves are twice as high as the spectrum specifies, they travel against the wind, and the "wavy" sample world (1 m/s wind) has a 0.83 m significant wave height because fetch is uncapped. Wind and current exert no force on the vessel; "wind" only shapes the waves.
- **The vessel does not ride waves realistically** (PH5): heave resonates (twice the water's motion, uncorrelated with it) while roll and pitch are pinned by damping values inherited from farol2's control model. The buoyancy and added-mass kernels themselves are correct, and steady surge speed matches the model exactly.
- **Physics is mirrored rather than shared** (see "Duplicated physics"): the Fossen kernel re-derives what PhysX applies, thrusters go through USD attributes twice, and parameters are hand-copied from farol2. Fixing that is also what makes an all-GPU pipeline possible; switching PhysX to GPU today crashes the ROS bridge and saves only about 2 ms per step for one vessel.
- Real-time factor is about 0.65 with one 1280×720 camera; rendering every physics step is ~65 % of the step cost (P1).
- Recommended first actions: fix B1 (one-line guard), add a command timeout, add `ROS_DOMAIN_ID` pass-through, make dropped commands visible, then decide the farol2 naming/thruster contract and write it down as a test.

## Scope and method

**Analyzed in depth** (per the instruction to focus on the Isaac Sim side): the superproject (`docker/`, `tools/`, `docs/`, `sample_scenarios/`), `modules/farol-isaac-cli`, `modules/isaac-water`, `modules/isaac-vessel-medusa` (`main.usda`, `thruster_script.py`; binary USD inspected only through the composed stage at runtime), `modules/isaac-worlds-sample` (TOML + composed stage).

**Analyzed only at the boundary**: `modules/farol2` — `farol2_interfaces`, `farol2_sim` (`auv_sim`, `sim_clock`, launch), `farol2_bringup` config for `mred`/`myellow` and the sim launch files, `farol2_description/urdf/mred.xacro`. The rest of farol2 (≈30 k lines: nav, inner loop, path following, planning, console) was **not reviewed**, built or tested.

**Commands run and results**

| Command | Result |
| --- | --- |
| `bash -n` on all 8 shell scripts | pass |
| `python3 -m compileall` on all Isaac-side Python | pass (bytecode removed afterwards) |
| `pyflakes`, `ruff`, `shellcheck` | not installed on the node; not run |
| `docker build` / `tools/build_sif.sh` | **not runnable**: no access to the Docker socket for this user |
| `farol --version`, `world list`, `vessel list` (in SIF, no GPU) | pass, 3–5 s each |
| `farol launch --streaming …` | click error "No such option: --streaming Did you mean --livestream?" |
| `farol launch --headless` with a scenario missing `"world"` / with a vessel named as world | traceback after ~60 s, **exit status 0** |
| `farol launch --headless calm_medusa.json` + SIGINT after 100 s (Slurm shard) | exits in 2 s, status 0; 7 PhysX errors at startup |
| Probe 1: calm world, 5 300 steps, scripted RPM commands, graph/QoS dump, cProfile | completed |
| Probe 2: wavy world; NaN/inf/wrong-size commands; stamp comparison; `render=False` | completed |
| Probe 3: two vessels with initial orientation and velocity | completed |
| Physics pass: standalone Warp kernels on GPU (sea state, propagation, wind angle; cube buoyancy; single-body Fossen) | completed; see Physics model review |
| Physics pass: wavy and calm worlds, 30 s free float + surge run, state from the physics tensor view | completed |
| Physics pass: PhysX GPU dynamics, with and without the ROS bridge | bridge crashes; runs without it |
| Container env check with `ROS_DOMAIN_ID=42` set on the host | variable is empty inside the container |

Runtime caveat: the only SIF available (`/scratch/evaristo/farol/farol-isaac.sif`, built 4 Nov) was **not built from this commit** (it contains `farol_gym`, `packages` and a `contained_flat` world that are not in this repo). All runs bound this repo's `modules/` read-only over `/opt/farol/modules`, so the Python and USD under test are this commit's, on Isaac Sim 6.2.0-rc.14. The Dockerfile itself is untested.

No dependency audit tool was run (no lockfile exists).

## Findings

### Bugs

**B1 — NaN RPM command becomes full forward thrust**
- **Severity**: High · **Confidence**: Confirmed
- **Location**: `MEDUSA/thruster_script.py:130-135`; no validation at `CLI/lib/ros_bridge.py:256-264`
- **What's wrong**: `cmd = max(-rpm_max, min(rpm_max, cmd))`. In Python `min(5000.0, nan)` returns `5000.0`, so a NaN command is clamped to `+rpmMax`. The bridge writes whatever float it receives into `thruster:rpmCmd`.
- **Impact**: any controller that emits NaN (division by zero, uninitialised estimate) produces maximum thrust instead of zero. `-inf`/`+inf` saturate correctly.
- **Evidence**: probe 2, vessel at rest, `rpm=[nan,0,0,0]` for 3 s → `thruster_rpm=[5000.0,0,0,0]`, yaw rate −45.9 °/s, 1.1 m/s surge. Same result in the two-vessel run (−57.8 °/s).
- **Suggested fix**: reject non-finite values in `_on_rpm_command` (drop the message or zero it) and add `if not math.isfinite(cmd): cmd = 0.0` in the script before the clamp.

**B2 — Camera messages are stamped on a clock running at 2× `/clock`**
- **Severity**: High · **Confidence**: Confirmed (symptom); cause Possible
- **Location**: `CLI/lib/ros_sensors.py:128-141` (Isaac `ROS2CameraHelper`/`ROS2CameraInfoHelper` stamp themselves) vs `CLI/lib/runtime.py:121-122` and `CLI/lib/ros_bridge.py:114-119` (`/clock` from `World.current_time`)
- **What's wrong**: two independent time sources. The camera helpers use Isaac's internal simulation time, which advanced 2/60 s per step in every run.
- **Impact**: with `use_sim_time`, images appear to come from the future (10 s ahead after 10 s); `message_filters` sync, TF lookups at the image stamp and bag replay all break.
- **Evidence** (probe 2, same in all three runs):

  | `/clock` | IMU stamp | `camera_info` stamp |
  | --- | --- | --- |
  | 0.1667 | 0.1667 | 0.2333 |
  | 5.0667 | 5.0667 | 10.0333 |
  | 10.0667 | 10.0667 | 20.0333 |
  | 24.4333 | 24.4333 | 48.7667 |

- **Suggested fix**: use one source. Either publish `/clock` and bridge stamps from Isaac's simulation time (the value the helpers use), or stop using the helpers' stamps. Check B12 first: the stage has two `PhysicsScene` prims, which is a plausible reason the internal time counts double.

**B3 — Vessel lidar never publishes**
- **Severity**: High · **Confidence**: Confirmed
- **Location**: `MEDUSA/main.usda:447-449` (remote `…/Isaac/5.1/…/Example_Solid_State.usda`), `CLI/lib/ros_sensors.py:196-271`
- **What's wrong**: Isaac Sim 6.2 rejects the lidar profile: `LidarCore::updateParams() -- invalid parameters … maxFireTime 99000000 is greater than patternFiringRateHz converted to nanoseconds 27777`. The topic is advertised but empty.
- **Impact**: `sensors/SolidStateLidar/point_cloud` delivered 0 messages in ~1 500 steps in each of three runs; consumers see a live publisher and wait forever.
- **Suggested fix**: vendor a lidar config valid for the pinned Isaac version into the extension (also removes the network dependency, see S2), and fail loudly if the render product produces no data.

**B4 — Namespace and thruster count do not match farol2's vehicle configs**
- **Severity**: High · **Confidence**: Confirmed
- **Location**: `CLI/lib/scenario.py:64-67`; `MEDUSA/main.usda:43-48`; `CLI/lib/ros_bridge.py:257-262`; `F2/farol2_sim/launch/farol2_sim.launch.py:32`; `F2/farol2_bringup/config/myellow/default/sim.yaml:32-38`; `F2/farol2_bringup/config/mred/default/allocation.yaml:13-17`
- **What's wrong**: (a) the namespace is derived from the extension name → `medusa_yellow0`; farol2 builds `<vehicle_name><id>` from its config folder names (`myellow`, `mred`, …), so no farol2 launch produces `medusa_yellow0`. (b) The vessel exposes 4 thrusters in `mred` order, while farol2's `myellow` config has 6 thruster frames; the bridge drops any message whose length is not 4.
- **Impact**: launching farol2 for `myellow` against the "medusa_yellow" vessel connects nothing; after manual remapping, every command is ignored. Only `mred` (with remaps) can drive it.
- **Evidence**: probe 1 and 2 sent 6-element and empty `rpm` arrays: thrusters stayed at 0 and nothing was printed.
- **Suggested fix**: make the namespace a scenario field (e.g. `"name": "mred0"`), and state in the vessel extension which farol2 config it implements; consider renaming the extension or adding the two missing thrusters.

**B5 — Bridge publishes only part of the `auv_sim` interface**
- **Severity**: High · **Confidence**: Confirmed
- **Location**: `CLI/lib/ros_bridge.py:1-17` (claims the vessel "can replace it in the farol2 stack"), `CLI/lib/ros_bridge.py:171-187`; compare `F2/farol2_sim/src/auv_sim.cpp:272-283`
- **What's wrong**: `auv_sim` also publishes `measurement/gnss` (`NavSatFix`), `measurement/velocity_over_ground` / `velocity_through_water` (DVL), and `measurement/depth`. The Isaac bridge publishes IMU and thruster RPM only. The vessel USD does contain DVL beam prims and GPS/pressure links, but nothing reads them.
- **Impact**: farol2's navigation filter gets no position, velocity or depth from Isaac, so closed-loop control cannot work without extra nodes fed from `sim/*` ground truth.
- **Suggested fix**: publish the missing measurements from ground truth first (as `auv_sim` does, `auv_sim.cpp:385-460`), then replace with sensor models.

**B6 — Dropped commands and missing message support are silent**
- **Severity**: Medium · **Confidence**: Confirmed
- **Location**: `CLI/lib/ros_bridge.py:247-252`, `:258-262`; `CLI/lib/app.py:10-14`
- **What's wrong**: these paths use `logging.warning`. In the default (non `-v`) mode nothing reached the console when wrong-length commands were dropped; the quiet Kit log settings appear to filter them.
- **Impact**: the two most likely integration failures (wrong thruster count, `farol2_interfaces` not importable → no subscription at all) look like a vessel that simply does not move.
- **Suggested fix**: `print` (as the "Linked vessel…" line does) or throttle-log to `rosout` via `self._node.get_logger()`; make a missing `ThrusterRPM` type a hard error unless explicitly allowed.

**B7 — Launch failures exit with status 0, after the full app boot**
- **Severity**: Medium · **Confidence**: Confirmed
- **Location**: `CLI/cli/__init__.py:77-90`, `CLI/lib/scenario.py:92-109`
- **What's wrong**: the scenario is parsed only after `create_simulation_app` (~60 s). Missing keys raise bare `KeyError`; exceptions leave through Kit and the process returns 0. There is no `try/finally`, so `simulation_app.close()` is skipped on error.
- **Evidence**: scenario without `"world"` → `KeyError: 'world'` at 63 s, `exit: 0`; vessel named as world → `ValueError`, `exit: 0`.
- **Suggested fix**: validate the JSON shape with click errors before starting Kit (extension lookups can stay after); wrap the run in `try/except` that calls `sys.exit(1)` and `finally` closes the app.

**B8 — `SimulatorRuntime.step(render=False)` corrupts the simulation**
- **Severity**: Medium · **Confidence**: Confirmed
- **Location**: `CLI/lib/runtime.py:117-120`; `MEDUSA/thruster_script.py:122`; `WATER/extension.py:231-262`
- **What's wrong**: thruster scripts and the water surface only advance on Kit updates. Without rendering they freeze, and PhysX rejects the hydrodynamic wrench: `PxRigidDynamic::addForce() not allowed while simulation is running. Call will be ignored.`
- **Impact**: the CLI always renders, so users are unaffected today; anyone using the `render` parameter (e.g. to go faster than real time) gets wrong dynamics. After 120 such steps in calm water a vessel had 14 °/s roll rate and had left the water.
- **Suggested fix**: remove the parameter, or move thruster and water updates to the physics-step callback so rendering can be decimated safely (see P1).

**B9 — PhysX thread-safety errors at startup in an unmodified launch**
- **Severity**: Medium · **Confidence**: Confirmed (symptom); cause unknown
- **Location**: appears around `CLI/lib/runtime.py:85-92`; readers of body state are `WATER/hydro.py:190-197`, `CLI/lib/ros_bridge.py:271-272` and the Isaac IMU / light-beam sensors on the vessel
- **What's wrong**: `PxRigidBody::getLinearVelocity() not allowed while simulation is running`, `Overlapping API read and write call detected during getLinearVelocity … resulting behavior is undefined`.
- **Evidence**: 7 such errors in the plain `farol launch --headless calm_medusa.json` run, 9 in probe 1, none in probes 2 and 3 — intermittent.
- **Suggested fix**: identify the reader (disable the IMU, then the DVL beams, then the hydro step in turn); see Open questions.

**B10 — Sensor frame ids are unprefixed and have no TF**
- **Severity**: Medium · **Confidence**: Confirmed
- **Location**: `CLI/lib/ros_sensors.py:135`, `:139`, `:243`; `CLI/lib/ros_bridge.py:236`, `:308-319`
- **What's wrong**: camera and lidar `frame_id` is the bare prim name (`Camera`), identical for every vessel; the IMU uses `<ns>/imu_link`. Only `world → <ns>/base_link` is broadcast, so none of these frames resolve.
- **Evidence**: two-vessel run: both `camera_info` topics report `frame_id='Camera'`; `/tf` contained exactly two edges.
- **Suggested fix**: prefix with the vessel identifier and publish static transforms `base_link → sensor` from the USD poses (converted to FRD).

**B11 — Vessel USD has composition errors and an unknown prim type**
- **Severity**: Low · **Confidence**: Confirmed
- **Location**: `MEDUSA/configuration/myellow_base.usd` (binary), `MEDUSA/main.usda:83`
- **What's wrong**: the composed stage reports unresolved references such as `myellow_physics.usd</visuals/myellow_imu_link>` introduced by `myellow_base.usd`. `DsorDvlSensor` has no registered schema, so the prim is typeless.
- **Impact**: missing visuals for several links; the DVL prim is inert.
- **Suggested fix**: re-export the asset or fix the reference targets; register the schema or use an `Xform` until a DVL model exists.

**B12 — Two `PhysicsScene` prims on the stage**
- **Severity**: Medium · **Confidence**: Confirmed (present); impact Possible
- **Location**: `CLI/lib/runtime.py:54-56`
- **What's wrong**: `World()` creates `/physicsScene` (TGS, 60 Hz, gravity 9.81), then the world USD is referenced at `/World` and brings its own `/World/physicsScene`. The vessel has no `physics:simulationOwner`.
- **Impact**: settings applied through `World` may not govern the scene the bodies are in; a likely contributor to B2.
- **Suggested fix**: reuse the world's scene (pass its path to `World`) or strip scenes from world assets and document that worlds must not carry one.

**B13 — Water extension: undeclared dependencies and incomplete shutdown**
- **Severity**: Low · **Confidence**: Confirmed (by reading)
- **Location**: `WATER/extension.py:59` (uses `omni.kit.context_menu`, never imported: see `:1-12`); `modules/isaac-water/exts/dsor.isaac_water/config/extension.toml:12-13`; `WATER/extension.py:61-70`
- **What's wrong**: only `omni.kit.uiapp` is declared, while the code needs `omni.physx`, `omni.timeline`, `omni.warp.core`, `usdrt`, `isaacsim.core.experimental.*` and `omni.kit.context_menu`. `on_shutdown` neither removes the context-menu entry nor deregisters `AddFossenPropertiesCommand`.
- **Impact**: works only because the Isaac app has already loaded these; hot reload in `run_dev.sh` stacks duplicate menu entries.
- **Suggested fix**: declare the dependencies, import the module, and undo both registrations on shutdown.

**B14 — Parameters and messages that do nothing**
- **Severity**: Low · **Confidence**: Confirmed
- **Location**: `WATER/fossen.py:21-23` vs `WATER/hydro.py:33-41`; `WATER/deformer.py:30`, `:111`; `WATER/extension.py:80`
- **What's wrong**: `fossen:restoring:*` attributes are created and shown to the user but never reach a kernel; `water:averageVelocity` is documented as "written every update()" and never written; the menu fallback message points to a `create_surface()` function that does not exist.
- **Suggested fix**: remove or implement.

**B15 — Inconsistent and hard-coded gravity**
- **Severity**: Low · **Confidence**: Confirmed (by reading)
- **Location**: `WATER/kernels/wave_vector.py:11` (9.8), `WATER/kernels/spectrums.py:61` (9.81), `WATER/buoyancy.py:24-25`, `WATER/kernels/fossen.py:178`
- **What's wrong**: dispersion uses 9.8 while its derivative uses 9.81; the Fossen solve assumes gravity is 9.81 along world −Z and water density 1025 regardless of the physics scene.
- **Suggested fix**: one constant, read gravity from the scene, expose density as a water-surface attribute.

**B16 — Buoyancy ignores the horizontal wave displacement that is rendered**
- **Severity**: Low · **Confidence**: Likely
- **Location**: `WATER/kernels/compose.py:33` vs `WATER/hydro.py:316-328`
- **What's wrong**: the mesh is drawn at `(x+dx, y+dy, h)` but physics samples `h` at the undisplaced `(x, y)`. In steep seas the hull floats on a surface slightly different from the one shown (and seen by cameras).
- **Suggested fix**: accept and document, or sample with a fixed-point correction.

**B17 — Smaller edge cases in the hydro model**
- **Severity**: Low · **Confidence**: Possible
- **Location and issue**:
  - `WATER/kernels/fossen.py:131` with `WATER/kernels/buoyancy.py:225`: Fossen terms need at least one *fully* submerged triangle; a coarse hull with only partly wet triangles gets buoyancy but no damping or added mass.
  - `WATER/buoyancy.py:80`: hull points are baked through the body's full matrix, so a scaled rigid-body prim gets a wrongly sized hull at runtime.
  - `WATER/extension.py:186-190`: the physics-step hook is installed only on a PLAY event; enabling the extension while already playing gives no buoyancy until stop/play.
  - `WATER/deformer.py:299`, `:545`: wave time is float32; small patches lose phase precision after long runs.
  - `MEDUSA/thruster_script.py:122-145`: motor dynamics integrate the Kit update `delta_time`; in the editor (`run_dev.sh`) that may not equal simulated time.

**B18 — Documentation and scripts that disagree with the code**
- **Severity**: Low · **Confidence**: Confirmed
- `docs/Usage/02-Headless-And-Streaming.md:20` documents `--streaming`; the option is `--livestream` (`CLI/cli/__init__.py:55`).
- `tools/farol.sh:4` and `tools/common.sh:1` call the script `run.sh`.
- `docs/Development/00-Project-Structure.md:9` ends mid-sentence; root `README.md` and three module READMEs are empty.
- `docs/Usage/00-Setup.md:21` says the SIF is "in your working directory"; scripts expect `/scratch/$USER/farol-isaac/farol-isaac.sif` (`tools/common.sh:11-12`).
- `CLI/scripts/record_camera_feed.sh:12-13` uses `/isaacsim` and `exts/isaacsim.ros2.bridge/jazzy/lib`; the image uses `/isaac-sim` and `exts/isaacsim.ros2.core/jazzy/lib` (`docker/farol:9`, `:23`). Its header and `record_camera_feed.py:1-7` refer to a `tests/` folder and a `/vehicle_0/…` topic that do not exist.
- Scenario `orientation` is radians (`CLI/lib/commands.py:36`), stated nowhere; confirmed by spawning with `[0,0,1.5708]` → NED yaw 0°.

### Security

**S1 — No DDS domain isolation between users**
- **Severity**: Medium · **Confidence**: Confirmed
- **Location**: `tools/common.sh:88-99`, `:131-135`; `docker/farol:19-23`
- **What's wrong**: `--cleanenv` removes `ROS_DOMAIN_ID`/`ROS_LOCALHOST_ONLY` and nothing re-adds them. Streaming ports are per-user (`tools/common.sh:18-23`) but the ROS graph is not.
- **Impact**: on the shared node two simulations publish the same `/clock` and `/medusa_yellow0/*`; either user (or any host on the LAN segment) can command the other's thrusters.
- **Evidence**: host `ROS_DOMAIN_ID=42` → empty inside the container. Two of this review's own jobs had to be serialised for this reason.
- **Suggested fix**: forward `ROS_DOMAIN_ID` (default it from the UID, like the ports) and `ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST` unless overridden.

**S2 — Runtime dependency on a remote asset**
- **Severity**: Low · **Confidence**: Confirmed
- **Location**: `MEDUSA/main.usda:448`
- **What's wrong**: the lidar is referenced from a public S3 URL at load time: an availability and integrity dependency outside the pinned image.
- **Suggested fix**: vendor the asset.

**S3 — Supply-chain pinning**
- **Severity**: Low · **Confidence**: Confirmed
- **Location**: `docker/Dockerfile:23` (`ros:jazzy-ros-base`, floating tag), `:29` (tag, not digest), `:46` (`click>=8.1`)
- **Suggested fix**: pin by digest and exact versions for reproducible images.

**S4 — Host-specific defaults**
- **Severity**: Low · **Confidence**: Confirmed
- **Location**: `tools/common.sh:13` (hard-coded default `FAROL_PUBLIC_IP`), `:21-23` (`uid % 1000` port offset: UIDs 1000 apart collide)
- **Suggested fix**: derive the IP from the host, check the port is free.

No secrets or credentials were found in the repository. Extension USD can run Python (`omni:scripting:scripts`, `MEDUSA/main.usda:165`) and `~/.local/share/farol-extensions` is always on the search path (`CLI/lib/extension.py:5`, `CLI/lib/app.py:27`); that is the intended trust model but worth knowing.

### Performance & optimization

Measured on an L40S shard, calm world, one vessel, headless, one raw-image subscriber: **25.8 ms/step mean (p99 91 ms), real-time factor 0.65**; 9.1 ms/step without rendering. cProfile over 200 steps attributes about 8.6 ms/step to Python-visible work.

**P1 — Rendering on every physics step**
- **Severity**: Medium · **Confidence**: Confirmed · **Location**: `CLI/lib/runtime.py:117-120`, `CLI/cli/__init__.py:86-87`
- **What's wrong**: one RTX render per 60 Hz physics step, at the camera's 1280×720.
- **Expected gain**: up to ~2.8× step time (25.8 → ~9 ms) on non-rendered steps; rendering at 20 Hz would bring RTF to about 1.1. The 9.1 ms figure comes from `step(render=False)`, which is itself broken (B8), so treat it as an estimate. **Effort**: M — needs B8 fixed first, because thrusters and water are driven by Kit updates.

**P2 — CPU physics with GPU Warp kernels: copies both ways every step**
- **Severity**: Medium · **Confidence**: Confirmed · **Location**: `WATER/hydro.py:197`, `:219`; `CLI/lib/runtime.py:54` (`World()` → device `cpu`)
- **What's wrong**: transforms and velocities go CPU→GPU and the wrench GPU→CPU each step; the module docstring's "everything stays on the GPU" does not hold in the CLI.
- **Evidence**: `warp…to()`/`clone` 0.39 s per 200 steps ≈ 2.0 ms/step; `apply_forces_and_torques_at_position` 1.8 ms/step including the copy back.
- **Expected gain**: ~2 ms/step (≈20 % of the non-render cost). **Effort**: S–M (run PhysX on GPU, or pick the Warp device to match the physics device).

**P3 — USD attributes as the thruster data bus**
- **Severity**: Low · **Confidence**: Confirmed · **Location**: `MEDUSA/thruster_script.py:130`, `:149`, `:158`; `WATER/fossen.py:118`; `CLI/lib/ros_bridge.py:264`, `:352`
- **What's wrong**: per thruster per update: one USD read and two writes, plus reads by the hydro step and the bridge; each write also fires stage notices.
- **Evidence**: `on_update` 0.92 ms/step for 4 thrusters; `_upload_thruster_wrenches` 0.4 ms/step.
- **Expected gain**: ~1.3 ms/step per vessel. **Effort**: M.

**P4 — Hull is the 414 k-triangle visual mesh**
- **Severity**: Low · **Confidence**: Confirmed · **Location**: `WATER/buoyancy.py:38-43`; vessel asset
- **What's wrong**: buoyancy integrates the full render mesh (406 088 faces) plus the altimeter and pressure-sensor housings every step.
- **Expected gain**: small on this GPU, but it makes a CPU fallback impractical and scales badly with vessel count. **Effort**: S (ship a decimated closed hull, deactivate the rest).

**P5 — Python ROS publishing on the sim thread**
- **Severity**: Low · **Confidence**: Confirmed · **Location**: `CLI/lib/ros_bridge.py:292-301`; `CLI/lib/ros_sensors.py:57-61`, `:71`
- **What's wrong**: 10 publishes per vessel per step (1.0 ms/step); JPEG encoding of each frame when the compressed topic is subscribed (not measured), with an extra byte copy.
- **Expected gain**: ~1 ms/step per vessel by decimating ground-truth topics. **Effort**: S.

**P6 — Startup time**
- **Severity**: Low · **Confidence**: Confirmed · **Location**: `CLI/lib/runtime.py:85-92`
- App boot ~60 s; warm-up + reset 8 s (calm) but **162 s on the first wavy-world run**. Not investigated further.

### Maintainability & code quality

**M1 — Duplicated environment and graph code** (Low, Confirmed)
- ROS environment setup exists three times and has already diverged: `docker/farol:19-32`, `tools/run_dev.sh:31-38`, `CLI/scripts/record_camera_feed.sh:12-17`.
- Camera and lidar graph builders are near copies: `CLI/lib/ros_sensors.py:113-170` and `:223-271`.

**M2 — Dead code** (Low, Confirmed)
- `CLI/lib/scenario.py:22-45` (`ScenarioRepository`, `load_scenario_data_from_dict`), `CLI/lib/commands.py:45-57` (`from_array`, an instance method that needs an instance to parse into), `CLI/lib/runtime.py:42` (`_command_queue`), `WATER/kernels/spectrums.py:4` and `:148` (unused kernels).

**M3 — Version drift** (Medium, Confirmed)
- `CLI/pyproject.toml:10,15` and `CLI/requirements.txt:3`, `modules/isaac-water/requirements.txt:3-4` pin Isaac Sim 5.1 / Python ≥3.11; the image is 6.2.0 / Python 3.12 (`docker/Dockerfile:18`, `docker/farol:31`); the lidar asset is a 5.1 URL; docs link 6.2.0.
- The SIF in use was built from a different tree than this commit (see Scope).

**M4 — Fragile API usage** (Low, Confirmed)
- Private attribute `_physics_rigid_body_view` (`WATER/hydro.py:188`).
- `isaacsim.core.api` and `isaacsim.core.prims` load from `extsDeprecated` in 6.2 (`CLI/lib/runtime.py:4`, `CLI/lib/commands.py:3`, `CLI/lib/ros_bridge.py:140`), while the water extension uses `isaacsim.core.experimental.prims`.

**M5 — Mixed reporting channels** (Low, Confirmed)
- `print` for status (`CLI/lib/ros_bridge.py:194`, `CLI/lib/ros_sensors.py:118-119`), `logging` for warnings that are then invisible (B6), `carb.log_warn` in `tools/dev_startup.py:26`.

## Physics model review

Added 2026-11-11 (second pass). Scope: what the simulator computes for water, waves, wind, added mass, damping and thrust; whether each part is right; where the same physics is computed twice; and what running everything on the GPU would take. Kernel-level results come from running this commit's Warp kernels standalone on an L40S shard; simulator-level results come from `farol`'s runtime on the two sample worlds (30 s free float, then 2000 RPM on both horizontal thrusters). Probe scripts and raw output are in `/scratch/evaristo/farol-isaac-analysis/phys/`.

### What is modelled

| Effect | Modelled? | How |
| --- | --- | --- |
| Hydrostatics (buoyancy, restoring moments) | Yes | Pressure `ρ g · depth` integrated over every hull triangle below the instantaneous wave surface (`WATER/kernels/buoyancy.py`) |
| Waves | Yes | FFT ocean: JONSWAP × Kitaigorodskii depth factor × Donelan–Banner spreading (`WATER/kernels/spectrums.py`), deep-water dispersion |
| Wave forcing on the hull | Partly | Only through the hydrostatic integral on the moving surface, plus drag on the orbital velocity sampled at one point |
| Added mass, Coriolis, damping | Yes | Fossen 6-DOF, diagonal coefficients, solved per step and applied as a correcting wrench on top of PhysX (`WATER/kernels/fossen.py`) |
| Thrust | Yes | Per-thruster RPM → delay + pole → quadratic thrust (`MEDUSA/thruster_script.py`), applied by PhysX |
| **Wind force on the vessel** | **No** | `water:wind_speed` / `water:wind_direction` only shape the wave spectrum |
| **Current** | **No** | `auv_sim` has a constant current with noise; Isaac has none |
| Radiation (wave-making) damping, diffraction, slamming, wave drift | No | — |
| Thrust loss out of water, advance-speed effect | No | Same as `auv_sim` |

### What checks out

- **Buoyancy kernel is exact.** Unit cube at five drafts: force equals `ρ g V_submerged` to the printed digit (5027.62, 7541.44, 10055.25, 2011.05, 0 N); zero torque when level; righting moment when rolled; a fully submerged cube under a 0.1 slope gets `−ρ g V · slope` horizontally (−1005.5 N), which is the correct long-wave Froude–Krylov force.
- **Added-mass solve is correct.** 10 N of surge thrust at rest gives 0.2083 m/s² = `F/(m + X_u̇)`; 1 N m of yaw gives `1/(I_zz + N_ṙ)`; the Munk moment for combined surge and sway matches `(X_u̇ − Y_v̇) u v`; a body at rest in a 0.5 m/s flow is dragged with the expected force; the implicit damping stays stable with the 3000 N m s/rad roll coefficient.
- **Steady surge matches the model.** In the calm world, 2 × 2000 RPM (14.2 N) settles at 0.750 m/s; the Fossen balance `0.2 u + 25 u² = 14.2` gives 0.750.
- **Wave kinematics are self-consistent.** The vertical water velocity equals the time derivative of the height field (correlation 1.000).
- **Wave time equals simulation time** in the CLI loop: 1800 steps advanced both by exactly 30.000 s.

### Findings

**PH1 — Waves are twice as high as the spectrum says**
- **Severity**: High · **Confidence**: Confirmed
- **Location**: `WATER/kernels/spectrums.py:123`, `:141-144`, `:220-222`
- **What's wrong**: `h0` gets variance `2 S Δk²` per cell, and each cell is then used twice (as `h0(k)` and as the conjugate at `−k`). The surface variance comes out as 4 × the integral of the spectrum, so heights, slopes and orbital velocities are all 2 × too large.
- **Evidence**:

  | Patch, grid, wind, fetch | Hs from the spectrum | Hs measured (4σ of the height field) |
  | --- | --- | --- |
  | 1000 m, 512, 10 m/s, 30 km | 1.09 m | 2.21 m |
  | 200 m, 512, 5 m/s, 10 km | 0.32 m | 0.64 m |
  | 100 m, 256, 5 m/s, 10 km, 20 m deep | 0.32 m | 0.65 m |
  | 1000 m, 512, 10 m/s, 1000 km (prim defaults) | 7.71 m | 12.47 m (few long modes dominate, so the ratio is noisier) |

- **Suggested fix**: replace the factor `2.0` in line 123 with `0.5`, and pin it with a test that compares `4·std(height)` with the integrated spectrum.

**PH2 — Waves travel against the wind**
- **Severity**: High · **Confidence**: Confirmed
- **Location**: `WATER/kernels/spectrums.py:212-222`
- **What's wrong**: the spectrum puts energy at wave vectors pointing downwind, but with `h0(k)·e^{+iωt}` each component moves toward `−k`.
- **Evidence**: cross-correlating the height field 0.5 s apart, for six wind directions: wind 0° → pattern moves toward 180°; 45° → −135°; 90° → −90°; −90° → 90°. In the wavy world (wind toward +X) the free-floating vessel drifted 6.5 m toward −X in 30 s.
- **Suggested fix**: use `e^{−iωt}` for the `h0(k)` term (negate `angle`); the velocity and displacement spectra follow automatically. This closes the open question from the first pass.

**PH3 — Wind directions near ±180° lose half the wave energy**
- **Severity**: Medium · **Confidence**: Confirmed
- **Location**: `WATER/kernels/spectrums.py:74-75`, `:114-115`
- **What's wrong**: `theta = atan2(k) − wind_angle` is not wrapped to [−π, π] before the `sech²(β θ)` spreading function, so one side of the wind direction falls outside the lobe.
- **Evidence**: sum of the spectrum 0.1477 for wind at 0°, ±45°, ±90°; 0.141 at ±135°; **0.0757 at 180°**, with the mean wave direction 21° off the wind.
- **Suggested fix**: wrap `theta` into [−π, π].

**PH4 — Sea state is not tied to the wind speed; fetch is uncapped**
- **Severity**: High · **Confidence**: Confirmed
- **Location**: `WATER/kernels/spectrums.py:78-79`; `WATER/deformer.py:34-40`; the sample worlds' `water:*` values
- **What's wrong**: JONSWAP is a fetch-limited spectrum. Nothing stops the fetch from exceeding the fully developed limit (`ω_p ≥ 0.84 g/U`), and every shipped setting does: fetch is 1000 km everywhere.
- **Evidence**:
  - `contained_wavy` is authored with a 1 m/s wind on a 20 m patch. Measured in the running simulator: **Hs = 0.83 m**. A fully developed sea for 1 m/s is about 0.02 m. (PH1 accounts for a factor 2 of this.)
  - Prim defaults (10 m/s, 1000 km): 12.5 m measured, against 2.1 m fully developed.
  - The 20 m patch cannot hold the 60 m peak wavelength the parameters ask for; the spectrum is cut at 20 m, so patch size sets the sea as much as wind does.
  - `contained_calm` gets its calm from wind 0.001 m/s with the wave pipeline still running (Hs 4 mm); `water:wavesEnabled = false` would skip the FFTs.
- **Suggested fix**: clamp `ω_p` to the Pierson–Moskowitz limit, or expose significant height and peak period directly, which is what users can actually check; warn when the peak wavelength exceeds the patch.

**PH5 — The vessel does not ride the waves: heave resonates, roll and pitch are locked**
- **Severity**: High · **Confidence**: Confirmed (behaviour); cause Likely
- **Location**: `MEDUSA/main.usda:51-52` and the `fossen:damping:*` values in `MEDUSA/configuration/*.usd`; `WATER/kernels/fossen.py:193-217`
- **Evidence** (wavy world, 30 s, no thrust):
  - Heave: vessel z standard deviation 0.46 m while the water under it moves 0.23 m; correlation between the two **−0.16**. The vessel origin ranged from +0.17 m to −1.57 m, so it is repeatedly more than a metre under water.
  - Roll 0.17° and pitch 0.32° standard deviation on a surface whose RMS slope is about 0.2 (11°).
  - Calm world: spawned 0.14 m above the water, the vessel overshoots to −0.62 m and is still oscillating ±0.03 m after 30 s.
- **Why**: the coefficients are farol2's `mred` set. There, roll/pitch damping of 3000 (linear and quadratic) is a device to keep a model with no restoring moments level; here the mesh buoyancy already provides real restoring moments, and 3000 simply pins the attitude. Heave has 70 kg of added mass on a 28 kg body with damping 4.18 + 40|w|, and no wave-making damping, so it is very lightly damped; the sample sea excites it directly.
- **Impact**: IMU, camera and lidar motion in waves are not representative; depth and altitude controllers see a disturbance the real vehicle does not.
- **Suggested fix**: identify heave/roll/pitch added inertia and damping for this hull (free-decay test, or a panel code such as Capytaine) rather than reusing a 4-DOF control model's numbers; give roll/pitch realistic values; spawn at the equilibrium draft.

**PH6 — Wave forcing is inconsistent between terms**
- **Severity**: Medium · **Confidence**: Confirmed (by reading); size of effect not isolated
- **Location**: `WATER/kernels/fossen.py:156-169`, `:187-217`; `WATER/kernels/buoyancy.py:205-211`; `WATER/hydro.py:316-328`
- **What's wrong**:
  - Coriolis and damping use velocity relative to the water, but the added-mass term uses the body's absolute acceleration; the matching inertia force from the water's own acceleration is missing.
  - Water velocity is sampled once per body, at the centre of mass's horizontal position, at the surface: no decay with depth, no variation along the hull.
  - Pressure is hydrostatic up to the instantaneous surface with no decay with depth, which overstates forcing from waves that are short compared with the draft.
  - Physics samples the height at the undisplaced grid position while the rendered surface is horizontally displaced (B16).
- **Impact**: wave-frequency forces are of the right kind but not the right size; the 0.22 m/s mean drift in the wavy run is larger than a real second-order drift would be for a vehicle this size. Cause of the drift not separated from PH5.
- **Suggested fix**: decide the intended fidelity. For control-stack testing, a documented "long-wave" model is defensible: add depth decay (`e^{kz}` per component is not available from a height grid, but a single decay at the peak wavenumber is) and the fluid-acceleration term.

**PH7 — The added-mass correction only knows about three forces**
- **Severity**: Medium · **Confidence**: Confirmed (by reading)
- **Location**: `WATER/kernels/fossen.py:171-180`, `:219-230`
- **What's wrong**: the kernel rebuilds what PhysX is about to apply (thrusters, buoyancy, gravity) and solves for the wrench that turns PhysX's `m·a` into `(m + m_A)·a`. Anything else PhysX applies is integrated with the dry mass only: contacts with walls or other vessels, joints, forces from other extensions, PhysX's own damping. Gravity is assumed to be 9.81 along world −Z, density 1025 (B15).
- **Impact**: collisions in the "contained" worlds respond as a 28 kg body, not a 48–98 kg one. Harmless for open-water control tests.
- **Suggested fix**: see "Duplicated physics" below; at minimum read gravity from the scene.

**PH8 — Fossen terms are all-or-nothing and referenced to the centre of mass**
- **Severity**: Low · **Confidence**: Confirmed (kernel test and reading)
- **Location**: `WATER/kernels/fossen.py:131`, `:135-137`; `WATER/fossen.py:15`
- **What's wrong**:
  - Added mass and damping switch on fully as soon as one triangle is fully wet and do not scale with immersion (kernel test: same thrust, zero wet triangles → no added mass at all).
  - Coefficients are applied about PhysX's centre of mass (−0.057, 0, −0.10 m from the body origin), not the reference point they were identified for.
  - `fossen:addedMass:offDiagonal` couples force and moment about the *same* axis (surge–roll, sway–pitch, heave–yaw). For a port–starboard symmetric hull those are zero; the couplings that matter (sway–yaw, heave–pitch) cannot be expressed.
- **Suggested fix**: scale by submerged volume fraction; state the reference point; replace the off-diagonal triple with the physically meaningful pairs or a full 6×6.

**PH9 — Isaac and `auv_sim` parameters have drifted further than first noted**
- **Severity**: Medium · **Confidence**: Confirmed
- **Location**: composed vessel stage vs `F2/farol2_bringup/config/mred/default/sim.yaml:24-30`

  | Quantity | Isaac | `auv_sim` (`mred`) |
  | --- | --- | --- |
  | Mass | 28 | 30 |
  | Inertia (roll, pitch, yaw) | 1.34, 2.82, 1.77 (computed by PhysX from colliders) | 1000, 1000, 4.14 |
  | Added mass, heave | 70 | 80.088 |
  | Linear damping (surge, sway, heave, yaw) | 0.2, 55, 4.18, 4.14 | 0, 55.1, 4.1879, 4.14 |
  | Quadratic damping (surge, heave, yaw) | 25, 40, 6 | 27.5, 40.96, 6.23 |

- **Impact**: yaw inertia including added mass is 2.27 against 4.64, so the same yaw moment accelerates the Isaac vessel about twice as fast; top speed differs by ~5 %.
- **Suggested fix**: one parameter source for both simulators (see below).

**PH10 — Smaller spectrum details**
- **Severity**: Low · **Confidence**: Likely
- `WATER/kernels/spectrums.py:109-112`: the high-frequency spreading exponent uses `exp(−0.567·ln(r)²)`; the Donelan–Banner form in Horvath (2015) is `exp(−0.567·ln(r²))`. The same branch also catches `ω/ω_p ≤ 0.56`, where the low-frequency formula should apply. Reference not re-checked against the paper in this pass.
- `WATER/kernels/spectrums.py:93-120` with `WATER/kernels/wave_vector.py:31`: `water:depth` attenuates the spectrum but the dispersion relation and group velocity stay deep-water, so shallow settings give the wrong wave speed.
- `WATER/kernels/gaussian.py:9`: the noise seed is fixed, so every run has the same sea. Good for repeatability; there is no way to ask for another realisation.
- `WATER/deformer.py:239`: the mesh spreads N samples over `size` with spacing `size/(N−1)` while the FFT period is `size/N` per sample: wavelengths are stretched by 0.4 % at N = 256.

### Duplicated physics

| What | Computed where | Consequence |
| --- | --- | --- |
| Rigid-body equation of motion | PhysX integrates it; `kernels/fossen.py` re-solves it every step to derive the correcting wrench | The kernel must mirror gravity, mass, inertia, centre of mass, the gyroscopic flag and every external force (PH7) |
| Thruster force | Applied by PhysX from `physxForce:force`; read back from USD, re-projected with a separately cached mount transform, and re-summed by `WATER/fossen.py:112-124` | Two paths that must agree; four USD reads plus NumPy per step (0.4 ms) |
| Thruster model | `MEDUSA/thruster_script.py` is a hand port of `F2/farol2_sim/src/auv_sim.cpp:650-738` | Already differs in time stepping; NaN handling differs (B1) |
| Hydrodynamic model | `kernels/fossen.py` and `auv_sim.cpp:760-835` implement the same Fossen equations | Two implementations to keep in step |
| Vehicle parameters | `sim.yaml` in farol2, USD attributes in the vessel extension | Drifted (PH9) |
| Restoring forces | Mesh buoyancy, plus unused `fossen:restoring:*` attributes (B14) | Dead parameters |
| Water surface | Height field for physics, displaced mesh for rendering (B16) | Two slightly different surfaces |
| Gravity / density | Scene value 9.81; constants 9.8, 9.81, 9.81, 1025 in four files (B15) | Inconsistent |
| Body state | Read by the hydro step (tensor view), the ROS bridge (deprecated `RigidPrim`), and the Isaac IMU; accelerations re-derived by finite difference in the bridge | Three readers, three conventions |
| Clocks | Thrusters and waves advance on Kit updates, rigid bodies on physics steps (B8) | Equal today only because the CLI does one of each per step |

Some of this is unavoidable. PhysX has a scalar mass, so direction-dependent added mass has to be a correction on top; the current "solve, then apply the difference" approach is sound and verified above. What can go is the mirroring:

1. **One hydro step that owns every non-contact force.** Move the thruster model into a batched Warp kernel (state arrays for command, delay line and RPM) and apply thrust as part of the same wrench. `PhysxForceAPI`, the per-thruster behaviour scripts and the USD attribute bus disappear, the kernel no longer has to guess what PhysX applies (only gravity remains), and B1, B8 and P3 are fixed in one place.
2. **Drive it from the physics step**, with wave time taken from the step count. Rendering can then be decimated safely (P1).
3. **One parameter file per vehicle**, used to author the USD attributes and farol2's `sim.yaml` (generate one from the other; do not hand-copy).
4. **One state source for the bridge**: the same tensor view the hydro step uses, with accelerations taken from the kernel's solved values instead of differencing.
5. **Delete what is unused**: `fossen:restoring:*`, the Phillips and conjugate kernels, `water:averageVelocity`.

The larger alternative is to make vessels kinematic and integrate the full 6-DOF model in Warp, as `auv_sim` does. That removes the duplication completely but gives up PhysX contact response and joints. Not recommended unless contact is irrelevant to the use case.

### Running everything on the GPU

**Where things run today** (calm world, one vessel, per physics step):

| Stage | Device | Cost |
| --- | --- | --- |
| Wave FFTs, surface mesh write | GPU (Warp, CUDA graph) | ~0.5 ms Python-visible |
| Buoyancy + Fossen kernels over 413 898 triangles | GPU (Warp) | hidden inside the copies below |
| PhysX rigid bodies | **CPU** | — |
| State up / wrench down (`.to()` and `apply_forces…`) | CPU ↔ GPU, synchronous | ~2.2 ms + ~2.0 ms (includes waiting for the kernels) |
| Thruster scripts, USD reads | CPU, Python | ~0.6 ms |
| ROS bridge | CPU, Python | ~1 ms |
| RTX render | GPU | ~65 % of the step (P1) |

**Trial: PhysX switched to GPU dynamics** (`SimulationManager.set_physics_sim_device("cuda:0")`, nothing else changed):

- The water extension works as is. `hydro.py` already follows the physics device; the vessel floats with the same heave behaviour and the CPU↔GPU copies vanish from the profile.
- **The ROS bridge crashes on the first step**: `lib/ros_bridge.py:271-274` receives CUDA tensors and passes them to NumPy (`TypeError: can't convert cuda:0 device type tensor to numpy`).
- With the bridge bypassed: Python-visible step time 5.9 ms against 8.0 ms (the bridge accounts for about 1 ms of the difference), real-time factor 0.70 against 0.63. Rendering still dominates.
- **Surge response differed**: 0.64 m/s and still rising 10 s after the thrust step, against 0.75 m/s reached on CPU. Not explained. Dynamics parity must be established before GPU results are trusted.
- `PxDirectGPUAPI::getRigidDynamicData(): not allowed while simulation is running` appeared 11 times at startup (the GPU counterpart of B9): reading state from inside the physics-step callback is not reliably allowed.
- CCD is switched off by the device change (the scene has it on for CPU).

**Assessment**

- For **one or a few vessels with ROS in the loop**, moving PhysX to the GPU buys about 2 ms of a 26 ms step. Decimating rendering (P1) and replacing the 414 k-triangle visual hull with a few thousand triangles (P4) are worth far more, and work on either device.
- For **many vessels or parallel environments without rendering** (reinforcement learning; a `farol_gym` directory exists in the older SIF), GPU end to end is the right target, and the batched design of `hydro.py` is already most of the way there. What is missing is exactly the duplication list above: thrusters as a kernel instead of Python scripts and USD attributes, commands and state exchanged as arrays, and no per-step host reads.
- The two questions therefore have the same answer. Step 1 of "Duplicated physics" is also the step that makes the pipeline GPU-clean; do that first, on CPU PhysX, then switch device and run a parity test.

**Order of work**

| # | Item | Effort |
| --- | --- | --- |
| 1 | Fix wave amplitude, direction and angle wrap (PH1–PH3); add the Hs and direction tests | S |
| 2 | Cap or re-parameterise the sea state (PH4); re-author the sample worlds | S |
| 3 | Re-identify heave/roll/pitch coefficients; spawn at equilibrium (PH5) | M |
| 4 | Thrusters into the hydro step; single wrench; physics-step clock | M |
| 5 | Single vehicle parameter source shared with farol2 (PH9) | S–M |
| 6 | Decimated closed hull mesh (P4) | S |
| 7 | Bridge reads the tensor view on any device; CPU/GPU parity test; then GPU PhysX as an option | M |
| 8 | Current, and wind force if needed, as explicit world attributes | S–M |

## Safety review

This repository is simulation-only, so nothing here moves a real vehicle directly. Items are rated for what they do to the simulated vehicle and for how they could hide or teach unsafe behaviour in the control stack tested against it.

| ID | Item | Severity | Status |
| --- | --- | --- | --- |
| SAF-1 | **No command watchdog.** `thruster:rpmCmd` holds the last value forever (`CLI/lib/ros_bridge.py:256-264`, `MEDUSA/thruster_script.py:130-135`). Measured: 2000 RPM and 0.75 m/s five seconds after the last command. `auv_sim` behaves the same (`F2/farol2_sim/src/auv_sim.cpp:324-330`). If a real thruster driver has a timeout, the simulator cannot exercise it; if it does not, this would be Critical on the vehicle. | High | Confirmed |
| SAF-2 | **NaN → full thrust** (B1). | High | Confirmed |
| SAF-3 | **Saturation and dead-zone** are implemented and work: 1e6 RPM → 5000, −inf → −5000, \|rpm\| < 430 → 0 (`MEDUSA/thruster_script.py:133-135`, `:148`). No acceleration/slew limit beyond the motor pole. | Low | Confirmed |
| SAF-4 | **No e-stop or pause path** over ROS: no service, no topic; the only stop is SIGINT, which exits in 2 s. Thruster force is zeroed on timeline stop (`MEDUSA/thruster_script.py:160-165`). | Medium | Confirmed (by reading + SIGINT test) |
| SAF-5 | **Wrong-length commands are dropped silently** (B4, B6): the last valid command stays active (combines with SAF-1). | Medium | Confirmed |
| SAF-6 | **Startup with partial data**: thrusters start at 0 and stay there until the first valid command; if `farol2_interfaces` cannot be loaded the vessel never subscribes (`CLI/lib/ros_bridge.py:181-187`). Safe, but silent. | Low | Confirmed (by reading) |
| SAF-7 | **Crash/restart**: an exception in the loop skips `runtime.stop()` and `simulation_app.close()` (`CLI/cli/__init__.py:83-90`) and still exits 0 (B7). Controllers keep running against a dead `/clock`. | Medium | Confirmed for init errors; Likely for mid-run |
| SAF-8 | **Cross-talk between users** (S1): another session on domain 0 can command the thrusters and publish a second `/clock`. | Medium | Confirmed |
| SAF-9 | **One ROS callback per vessel per step** (`CLI/lib/ros_bridge.py:266-268`) with queue depth 1: commands arriving faster than 60 Hz sim time are discarded, which is acceptable; at RTF 0.65 a 10 Hz wall-clock controller is effectively faster in sim time than intended unless it uses `use_sim_time`. | Low | Likely |

None of the safety behaviours above has a test.

## Sim vs real divergence

Three environments are relevant: Isaac (this repo), farol2 `auv_sim`, and the real vehicle (farol2 drivers, not reviewed).

| Aspect | Isaac | `auv_sim` | Assessment |
| --- | --- | --- | --- |
| Namespace | `medusa_yellow0` | `<vehicle_name><id>` e.g. `mred0` | Risky (B4) |
| Thrusters | 4, `mred` order | from config: 4 (`mred`) or 6 (`myellow`) | Risky for `myellow` (B4) |
| Thruster model | same pole/delay/curve, real `dt` | fixed `period: 0.01` | Intentional (`thruster_script.py:22-24`) |
| Mass, inertia, added mass, damping | see PH9 | see PH9 | Unexplained differences; yaw responds about 2× faster in Isaac |
| Restoring forces | mesh buoyancy on a wave field | sphere-volume model | Intentional |
| Waves | yes (FFT spectrum; height 2× and direction reversed, PH1–PH2) | none | Isaac-only, currently wrong |
| Current | none | constant with noise | Gap |
| Wind force | none | none | Same |
| Heave / roll / pitch in waves | heave resonant, attitude pinned (PH5) | no waves | Not representative of the vehicle |
| GNSS, depth, DVL topics | not published | published | Risky (B5) |
| IMU `frame_id` | `<ns>/imu_link` | empty | Harmless |
| Sensor noise | none | configurable | Gap |
| `/clock` | every step, reliable volatile (`ros_bridge.py:112`) | `sim_clock`: reliable transient-local depth 1 (`F2/farol2_sim/src/sim_clock.cpp:38-39`) | Compatible; **two clocks if `start_vehicle_sim.launch.py` is used** (`:23-45`) |
| Rate | 60 Hz sim time, RTF ≈ 0.65 | `node_frequency` | Controllers must use sim time |
| Command timeout | none | none | Both diverge from any real driver timeout (SAF-1) |
| Camera / lidar | camera yes (bad stamps), lidar silent | none | Isaac-only |
| Real-only paths | — | — | `start_vehicle_real.launch.py` and drivers are never exercised here |

Sim/real selection in farol2 is by launch file (`start_vehicle_sim` vs `start_vehicle_real`) and the `use_sim_time` argument of `start_farol2.launch.py`. Nothing in the Isaac side selects hardware; there is no `ros2_control`, Nav2, MoveIt, lifecycle or composable node involved.

## Node graph and QoS audit

Reconstructed from code and confirmed with `get_publishers_info_by_topic` at runtime. All endpoints are RELIABLE + VOLATILE (KEEP_LAST); no incompatibilities were found between the bridge and default-QoS or best-effort subscribers.

```mermaid
flowchart LR
  subgraph farol2["farol2 stack (not in image)"]
    ALLOC["actuator_allocation"]
    NAV["nav filter"]
  end
  subgraph isaac["Isaac Sim process (farol launch)"]
    CLK["/farol_isaac_clock"]
    BR["/NS/isaac_sim<br/>(VesselRosBridge)"]
    OG["OmniGraph helpers<br/>(camera, camera_info, lidar)"]
    JPG["/NS/camera_compressed_publisher"]
    THR["RPMThruster scripts ×4<br/>(USD attrs)"]
    HYD["dsor.isaac_water<br/>buoyancy + Fossen"]
  end
  ALLOC -- "/NS/allocation/rpm_command<br/>ThrusterRPM · depth 1 · ⚠ length must be 4, NaN unchecked" --> BR
  BR -- "thruster:rpmCmd" --> THR
  THR -- "physxForce:force" --> HYD
  CLK -- "/clock · Clock · depth 10" --> farol2
  BR -- "/NS/measurement/imu · Imu · depth 10" --> NAV
  BR -- "/NS/measurement/thruster_rpm · ThrusterRPM" --> NAV
  BR -- "/NS/sim/* ×6 · Vector3 (deg for angles)" --> X1["ground-truth consumers"]
  BR -- "/tf · world→NS/base_link · depth 100" --> X2["tf2"]
  OG -- "/NS/sensors/Camera/rgb, camera_info<br/>⚠ stamps at 2× /clock, frame_id 'Camera'" --> X3["perception"]
  OG -. "/NS/sensors/SolidStateLidar/point_cloud<br/>⚠ never publishes" .-> X3
  JPG -- "/NS/sensors/Camera/rgb/compressed<br/>stamp from /clock source" --> X3
  NAV -. "⚠ expects gnss, depth, velocity_over_ground:<br/>no publisher" .- BR
```

| Topic | Type | Publisher QoS | Notes |
| --- | --- | --- | --- |
| `/clock` | `rosgraph_msgs/Clock` | reliable, volatile, depth 10 | ⚠ conflicts with farol2 `sim_clock` if both run |
| `/<ns>/allocation/rpm_command` | `farol2_interfaces/ThrusterRPM` | (subscriber) reliable, depth 1 | ⚠ B1, B4 |
| `/<ns>/measurement/imu` | `sensor_msgs/Imu` | reliable, depth 10 | covariances left at 0 |
| `/<ns>/measurement/thruster_rpm` | `ThrusterRPM` | reliable, depth 10 | |
| `/<ns>/sim/{position,body_velocity,orientation,orientation_rate,body_acceleration,angular_acceleration}` | `geometry_msgs/Vector3` | reliable, depth 10 | unstamped by design (mirrors `auv_sim`) |
| `/tf` | `tf2_msgs/TFMessage` | reliable, volatile, depth 100 | one edge per vessel; ⚠ no sensor frames |
| `/<ns>/sensors/<Cam>/rgb`, `camera_info` | `Image`, `CameraInfo` | reliable, volatile | ⚠ B2, B10; large reliable messages can stall on lossy links |
| `/<ns>/sensors/<Cam>/rgb/compressed` | `CompressedImage` | reliable, depth 10 | only encoded while subscribed |
| `/<ns>/sensors/<Lidar>/point_cloud` | `PointCloud2` | reliable, volatile | ⚠ B3 |

TF, clock and units: no `lookupTransform` calls exist on the Isaac side. All bridge stamps come from one sim-time value per step. ENU→NED/FLU→FRD conversion was checked numerically (zero ENU orientation → NED yaw 90°; ENU yaw 90° → NED yaw 0°; world +X velocity → +surge) and by thruster response (both horizontals forward → +surge; `rpm[0]` alone → negative yaw, `rpm[1]` alone → positive yaw; verticals push down), all consistent with farol2's `mred` allocation. Angular rates are converted to deg/s correctly.

## Test coverage gaps

Nothing outside farol2 has tests. Ranked by risk:

1. Thruster model (`MEDUSA/thruster_script.py`): saturation, dead-zone, NaN, delay, pole — pure arithmetic, testable without Isaac if the maths is split from `BehaviorScript`.
2. Frame conversion (`CLI/lib/ros_bridge.py:56-90`): pure functions, currently importable only inside Kit because of the top-level `import omni.usd` (`:25`).
3. farol2 contract: topic names, namespace, thruster count/order, units — a headless launch test that subscribes and commands (the probes from this review are a starting point).
4. Command staleness and wrong-length handling.
5. Scenario parsing and error exit codes (`CLI/lib/scenario.py`), testable with a stubbed `find_extension`.
6. Buoyancy and Fossen kernels: Warp runs on CPU; the cube and single-body checks from the physics pass (`/scratch/evaristo/farol-isaac-analysis/phys/waves.py`) are ready to become tests. The wave spectrum needs a GPU: assert `4·std(height)` against the integrated spectrum, propagation direction against wind, and energy independent of wind angle (PH1–PH3).
7. Time base: assert every stamped topic equals `/clock`.
8. Shell tooling: `shellcheck` and a dry-run of argument assembly in `tools/farol.sh`.

## Dependency review

| Dependency | Where | Note |
| --- | --- | --- |
| Isaac Sim 6.2.0 | `docker/Dockerfile:18` | actual runtime; SIF tested was `6.2.0-rc.14` |
| `isaacsim[all,extscache]==5.1.0.0`, `isaacsim-core/app==5.1.0.0` | `CLI/pyproject.toml:15`, `CLI/requirements.txt:3`, `modules/isaac-water/requirements.txt:3-4` | stale; unused by the image (`--no-deps`) |
| `usd-core`, `numpy` | `CLI/pyproject.toml:13-14` | must not be installed into Kit (`docker/Dockerfile:43-45`) |
| `click>=8.1` | `docker/Dockerfile:46` | unpinned; Kit already bundles a click |
| `cv2` | `CLI/lib/ros_sensors.py:4` | used, undeclared (comes with Isaac) |
| `warp` 1.17 | water extension | comes with Isaac; `tile_ifft` needs a CUDA build |
| `ros:jazzy-ros-base` | `docker/Dockerfile:23` | floating tag; must stay ABI-compatible with Isaac's bundled Jazzy |
| Deprecated `isaacsim.core.api` / `isaacsim.core.prims` | CLI | will disappear in a later Isaac release (M4) |
| Remote lidar USD (Isaac 5.1 assets) | `MEDUSA/main.usda:448` | broken on 6.2 (B3) |

No lockfile exists, so no vulnerability audit was possible.

## General recommendations & tips

- **Write the farol2 contract down once and test it.** A single table (namespace, topics, types, units, thruster order per vehicle) owned by the vessel extension, checked by a headless test. Most High findings are contract drift.
- **One time source.** Decide whether `World.current_time` or Isaac's simulation time is authoritative and stamp everything, including `/clock`, from it.
- **Drive thrusters and water from the physics step**, not Kit updates. That removes B8, makes rendering decimation (P1) safe, and makes thruster dynamics independent of frame rate.
- **Split pure maths from Kit code** (`ros_bridge` conversions, thruster dynamics, scenario parsing) so `pytest` can run on the login node without a GPU.
- **CI on the cheap parts**: `ruff`, `shellcheck`, `pytest` for pure modules, `usdchecker`/composition-error check on vessel and world assets, a `docker build` on a runner with Docker access. Add one nightly Slurm smoke test (`farol launch --headless` for 10 s, assert topics and stamps).
- **Make the vessel self-describing**: namespace, farol2 config name and thruster frame names as USD attributes, validated at spawn, instead of positional conventions in a doc string.
- **Per-user isolation by default** in `tools/common.sh` (domain ID from UID), mirroring what is already done for streaming ports.
- **Scenario schema**: validate before boot; add `name`, units in the docs, and an optional `render_every` / camera rate.
- **Pre-commit**: forbid `__pycache__`, check that `docker/farol` and `tools/run_dev.sh` ROS blocks are identical (or source one file).
- **Build provenance**: stamp the git SHAs of the superproject and submodules into the image and print them in `farol --version`; today a SIF can silently come from another tree.

## Prioritized action plan

| # | Item | Severity / value | Effort | Order |
| --- | --- | --- | --- | --- |
| 1 | Reject non-finite RPM (B1) | High | S | now |
| 2 | Forward/derive `ROS_DOMAIN_ID` (S1) | Medium, affects every shared-node user | S | now |
| 3 | Make dropped commands and missing msg support visible (B6) | Medium | S | now |
| 4 | Fix docs: `--livestream`, script names, radians, SIF path (B18) | Low | S | now |
| 5 | Non-zero exit + pre-boot scenario validation (B7) | Medium | S | now |
| 6 | Command timeout in bridge or thruster script (SAF-1) | High | S | next |
| 7 | Prefix sensor frame ids, publish static TF (B10) | Medium | S–M | next |
| 8 | Scenario-level vessel name; document `mred` mapping (B4) | High | S–M | next |
| 9 | Single time source for all stamps (B2); resolve duplicate physics scene (B12) | High | M | next |
| 10 | Vendor a valid lidar config (B3, S2) | High | M | next |
| 11 | Publish GNSS/depth/DVL from ground truth (B5) | High | M | then |
| 12 | Unit tests for pure maths + headless smoke test + CI | High value | M | then |
| 13 | Move thruster/water updates to the physics step; decimate rendering (B8, P1) | Medium, ~2× speed | M–L | then |
| 14 | Match Warp device to physics device (P2); decimated hull (P4) | Medium | S–M | then |
| 15 | Clean up: deps pins, dead code, extension deps, duplicated env blocks (M1–M4, B13, B14) | Low | S | ongoing |
| 16 | Track down startup PhysX errors (B9) | Medium | M | ongoing |
| 17 | Wave amplitude, direction, angle wrap, sea-state cap (PH1–PH4) | High | S | now |
| 18 | Heave/roll/pitch coefficients for this hull (PH5) | High | M | next |
| 19 | Thrusters and all hydro forces in one physics-step kernel; single parameter source (Duplicated physics 1–3; subsumes item 13) | High value | M–L | then |
| 20 | Device-agnostic bridge, CPU/GPU parity test, optional GPU PhysX | Medium | M | after 19 |

## Open questions

- Which farol2 vehicle is the Isaac "medusa_yellow" meant to be? Geometry and thruster layout follow `mred`; the name and visuals say `myellow`.
- Do the real thruster drivers time out on stale commands? That decides whether SAF-1 should be modelled in the simulators.
- Are the mass (28 vs 30 kg), heave added mass (70 vs 80.088) and damping differences from `auv_sim` deliberate (commit "changes added mass parameters")?
- What issues the PhysX read-during-simulate errors at startup (B9): the Isaac IMU, the light-beam DVL prims, or the hydro step?
- Why did warm-up + reset take 162 s on the first wavy-world run but 8 s on the calm world?
- Is the doubled internal simulation time (B2) caused by the second `PhysicsScene`? Not verified.
- What sea states should the simulator reproduce (significant height and period ranges)? That decides whether to keep wind/fetch as inputs (PH4).
- Is contact response needed (walls, docking, multiple vessels)? If not, integrating the vessel model outside PhysX becomes an option.
- Is the goal of GPU execution throughput for many environments, or speed for one vessel? The answer changes the priority of items 19–20.
- Why does surge respond more slowly under GPU dynamics (0.64 m/s vs 0.75 m/s after 10 s)?
- What causes the 0.22 m/s drift in the wavy world: the missing fluid-acceleration term, surface-only velocity sampling, or the heave resonance (PH5, PH6)?
- Is the Medusa visual mesh a closed volume with the right displacement? Equilibrium has the body origin 0.16 m below the surface; not compared with the real draft.
- Is `step(render=False)` meant to be supported (faster-than-real-time training, e.g. the `farol_gym` directory present in the existing SIF)?
- Which tree was `/scratch/evaristo/farol/farol-isaac.sif` built from, and is the Dockerfile in this commit known to build?
- Is `ros:jazzy-ros-base` guaranteed ABI-compatible with the Jazzy libraries bundled in Isaac Sim 6.2 for future message changes?

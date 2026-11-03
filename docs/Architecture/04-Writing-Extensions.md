# Writing your own world or vessel

Worlds and vessels are ordinary Isaac Sim extensions that the CLI discovers by a `[farol]` section. The sample repositories are the templates: [Isaac-Worlds-Sample](https://github.com/dsor-isr/Isaac-Worlds-Sample) and [Isaac-Vessel-Medusa](https://github.com/dsor-isr/Isaac-Vessel-Medusa).

## Layout

```
my-repo/source/exts/my.worlds.harbor/
├── config/extension.toml
└── data/main.usd          # or main.usda / main.usdc
```

Both `modules/<repo>/exts/*` and `modules/<repo>/source/exts/*` are picked up by the image and by `run_dev.sh`.

## World

```toml
[package]
version = "1.0.0"
title = "Harbor"
description = "A harbor with swell"
category = "Simulation"
keywords = ["world", "marine"]

[farol]
type = "world"
```

The USD is referenced at `/World`. Include a water surface prim (*Create > Isaac Water > Water Surface* in the editor) and tune its `water:*` attributes, see [Runtime](01-Runtime.md#water).

## Vessel

```toml
[farol]
type = "vessel"
```

The USD's default prim must be a rigid body. The CLI and Isaac-Water look for these custom properties on the root prim:

| Property | Needed for | Meaning |
| --- | --- | --- |
| `rel actuators` | RPM commands | Thruster prims, **in the order of farol2's `allocation.thrusters.frames`**. Each needs a `thruster:rpmCmd` float attribute (the `RPMThruster` behavior script creates it) |
| `rel sensors:imu` | `measurement/imu` | One IMU prim. Optional `farol:frameId` string on it sets the frame name, otherwise the parent prim name is used |
| `rel sensors:camera` | camera topics | Camera prims. Topics are named after the prim |
| `rel sensors:lidar` | lidar topics | `OmniLidar` prims |
| `fossen:*` attributes | hydrodynamics | Added mass, damping and restoring terms, see Isaac-Water's *Add Fossen Properties* menu |

Missing relationships are not fatal: the CLI logs a warning and skips that interface.

## Try it without rebuilding the image

```bash
git clone --recurse-submodules git@github.com:dsor-isr/Farol-Isaac.git
cd Farol-Isaac
# drop your extension repo next to the others
cp -r ~/my-repo modules/my-repo
tools/run_dev.sh          # editor, with every extension in modules/ enabled
```

When it works, add the repo as a submodule and rebuild the image.

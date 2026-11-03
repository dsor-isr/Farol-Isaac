# Scenario cookbook

A scenario is a JSON file with a world and a list of vehicles. Save any of these and run:

```bash
tools/farol.sh launch --headless my_scenario.json
```

## Schema

| Key | Required | Default | Meaning |
| --- | --- | --- | --- |
| `world` | yes | | World extension name, see `farol world list` |
| `vehicles` | yes | | List of vehicles |
| `vehicles[].vessel` | yes | | Vessel extension name, see `farol vessel list` |
| `vehicles[].position` | no | `[0,0,0]` | `[x, y, z]` in the Isaac world (ENU), meters |
| `vehicles[].orientation` | no | `[0,0,0]` | `[roll, pitch, yaw]` |
| `vehicles[].linear_velocity` | no | `[0,0,0]` | `[x, y, z]` |
| `vehicles[].angular_velocity` | no | `[0,0,0]` | `[x, y, z]` |

Vehicle `i` gets the ROS 2 namespace `<vessel name><i>`, so the first Medusa is `/medusa_yellow0`.

> Positions are in Isaac Sim's world frame. ROS topics such as `sim/position` are NED, so x and y swap and z flips sign. Values must stay inside the walls of the contained worlds.

## Calm water, one vessel

The shipped `sample_scenarios/calm_medusa.json`:

```json
{
  "world": "dsor.worlds.sample.contained_calm",
  "vehicles": [
    { "vessel": "dsor.vessels.medusa_yellow" }
  ]
}
```

## Waves, one vessel

```json
{
  "world": "dsor.worlds.sample.contained_wavy",
  "vehicles": [
    { "vessel": "dsor.vessels.medusa_yellow" }
  ]
}
```

## Two vessels side by side

Namespaces are `/medusa_yellow0` and `/medusa_yellow1`.

```json
{
  "world": "dsor.worlds.sample.contained_calm",
  "vehicles": [
    { "vessel": "dsor.vessels.medusa_yellow", "position": [0.0, -2.0, 0.0] },
    { "vessel": "dsor.vessels.medusa_yellow", "position": [0.0, 2.0, 0.0] }
  ]
}
```

## Start with a push

A vessel that already moves forward at 0.5 m/s and rotated 90 degrees. Check the angle unit against your needs in `lib/commands.py` (they go straight to `euler_angles_to_quat`).

```json
{
  "world": "dsor.worlds.sample.contained_calm",
  "vehicles": [
    {
      "vessel": "dsor.vessels.medusa_yellow",
      "position": [0.0, 0.0, 0.0],
      "orientation": [0.0, 0.0, 90.0],
      "linear_velocity": [0.5, 0.0, 0.0]
    }
  ]
}
```

## Check a scenario before a long run

```bash
tools/farol.sh world list
tools/farol.sh vessel list
tools/farol.sh launch --headless my_scenario.json   # errors out early on an unknown name
```

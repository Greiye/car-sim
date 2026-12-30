# Street Car

Two drop-in cars for 3D games in Godot 4.4+. Metres, front facing -Z.

| Scene | Drives like |
|---|---|
| `street_car_3d.tscn` | the Prompt Street arcade car |
| `sim/sim_car_3d.tscn` | a real car: suspension, tyre slip, engine, gearbox and differential |

Both take the same inputs and share the camera and effects, so you can swap one for the other.

The car model needs a credit line in your game: see `CREDITS.md`.

## Add it to a game

1. Copy `addons/street_car/` into your project. There is no plugin to enable.
2. Drag either car scene into a scene that has a floor with collision.
3. Optional: add a `Camera3D`, attach `street_car_camera.gd` and set `target` to the car.

WASD or arrows, Space and a gamepad work at once. To rebind, define `car_left`, `car_right`,
`car_throttle`, `car_brake`, `car_handbrake` and `car_nitrous` in the Input Map.

## Drive it from code

Turn `player_controlled` off, then set these on the car each physics frame:

| Set | Range |
|---|---|
| `steer_input` | -1 left to 1 right |
| `throttle_input`, `brake_input` | 0 to 1; brake reverses once stopped |
| `handbrake_input` | bool |

| Read | Meaning |
|---|---|
| `global_position`, `global_rotation.y` | position and heading |
| `speed` | m/s, negative in reverse |
| `slip` | sideways slide in m/s, for tyre noise and smoke |
| `skid` | 0 to 1, how hard the tyres are skidding |
| `surface` | road, pavement or grass |
| `bumped(impact_speed, collider)` | signal on a hit above 1.5 m/s |

`reset_to(transform)` moves the car and stops it.

## Change the arcade car

- **Handling:** give `tuning` a new `StreetCarTuning` resource and edit its numbers.
- **Weather** (both cars): `grip_scale` is 1 dry, 0.8 wet, 0.62 snow.
- **Surfaces** (both cars): put floor bodies in the group `car_grass` or `car_pavement`. Anything else is road.
- **Brake to drift:** turn on `brake_to_drift` in the tuning. Tap the brake while turning to slide.
  More throttle widens the angle. It is off by default, and on in the demo.
- **Colour** (both cars): `color` and `trim_color` on the `Body` node.
- **Model:** put your body under `Visual/Chassis`, so it leans, and your wheels under `Visual`.
  Then point the car's wheel lists and the `SkidMarks` wheel list at your wheels. In each wheel,
  put the parts that roll under a node called `Spin`; anything else, such as a caliper, only steers.
- **2D:** `StreetCarSim` is the driving maths alone. Call `step()` and move your own node.

## The simulation car

`SimCar3D` is a `RigidBody3D`. It adds these to the table above:

| Property | Meaning |
|---|---|
| `automatic` | off for manual: E and Q, or the gamepad shoulder buttons, or `shift(1)` and `shift(-1)` |
| `anti_lock_brakes`, `traction_control` | turn off for lock-ups and power slides |
| `steering_help` | eases the lock at speed and steers into slides; turn off for a steering wheel |
| `gear`, `engine_rpm` | for the dashboard; gear 0 is neutral and -1 is reverse |
| `corners` | live `load`, `slip`, `compression` and `spin_speed` of each wheel |
| `gear_changed(gear)` | signal |

### Car types

Assign one of these to `tuning`, or call `use_tuning(load(...))` while the game runs. Call it again
after you change numbers on a tuning that is in use.

| File in `sim/cars/` | Drive | 0-100 km/h | Top km/h | Character |
|---|---|---|---|---|
| none (default) | rear | 6.6 s | 231 | balanced saloon |
| `sports.tres` | rear, engine behind | 3.6 s | 325 | most grip, spins if you floor it in a corner |
| `muscle.tres` | rear | 6.2 s | 266 | heavy, soft, easy to slide |
| `rally.tres` | all four | 4.0 s | 262 | long suspension, grips on grass |
| `hatch.tres` | front | 7.8 s | 201 | safe, runs wide under power |

### Driving aids

`use_aids()` sets them all: `EASY` adds `stability_control`, `NORMAL` is the default, and
`SIMULATION` turns everything off, including the automatic gearbox.

### Crash damage

Add a `Node` with `sim/crash_damage.gd` under the car and set its `car`. Hard hits then weaken the
engine, bend wheels so the car pulls to one side, and burst tyres, which run on the rim.
`repair()` mends everything, `repair(0)` to `repair(3)` one wheel, and `enabled` switches it off.

### Your own numbers

Give `tuning` a new `SimCarTuning` resource. Good places to start:

- **Front, rear or four-wheel drive:** `front_drive` 1, 0 or 0.4.
- **More oversteer:** raise `rear_anti_roll` or lower `rear_grip`. For understeer, do the opposite.
- **Race car:** lower `mass_height`, stiffen the springs and dampers, and raise `downforce_area`.
- **Your model:** move the four wheel nodes. Their places set the wheelbase and track.

It costs far more to run than the arcade car, so use the arcade car for crowds of traffic.
Each wheel feels the ground through one ray at its centre.
It does not ride along with moving platforms; the arcade car does.

## Nitrous

Works with either car. Add a `Node` with `nitrous.gd` under the car and set its `car`. Hold Shift, or
X on a gamepad, to use it. Sliding refills it. For a car driven by code, set `nitrous_input`.

## Effects

These only follow the car, so they never change how it drives. Each is a node in the car scene:
adjust it in the Inspector, or delete it if you don't want it.

| Node | What it does |
|---|---|
| `Visual/Chassis` | arcade car only; leans in corners and pitches under braking; to turn it off, set `roll` and `pitch` to 0 |
| `SmokeLeft`, `SmokeRight` | tyre smoke, or dust on grass |
| `SkidMarks` | rubber on road and pavement; keeps the newest 1200 pieces; `clear()` wipes them |
| `Sound` | engine and tyre sound, made in code; assign your own loops to `Engine` and `Tyres` to replace it |

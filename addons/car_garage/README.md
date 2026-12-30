# Car Garage

See through a `SimCar3D` to its parts, take them off, mend or replace them, and feel the result
when you drive. Needs `addons/street_car/`. Godot 4.4+.

Try it: open `garage_demo/garage_demo.tscn` and press F6. Drive onto the lift, stop, press G.

## Add it to a game

1. Copy `addons/street_car/` and `addons/car_garage/` into your project.
2. Put `garage/car_garage.tscn` in a level, on the floor. The car parks facing its -Z.
3. Add a node with `car_condition.gd` as a child of your car, so its parts wear from the start.

`CarXray` works on its own too: add a node with `xray/car_xray.gd` to a car and set `mode` to
`BODY` or `DEEP`. The parts follow the suspension, steering and engine while you drive.
Both work with `SimCar3D` only, not the arcade car.

## Controls in the garage

| Input | Does |
|---|---|
| Click, then hold | choose a part, then unbolt it or fit it |
| Right-drag, wheel | look around, zoom |
| X, L, H, E | X-ray, lift, hood, engine |
| Esc | let go of the part, then leave |

## Connect your other modules

Nothing here knows about your other modules. They talk to it through these calls and signals.

```gdscript
var condition := CarCondition.of(car)      # or null
```

**Player profile, save file**

```gdscript
profile["car"] = condition.to_dict()       # plain data, safe for JSON
condition.from_dict(profile["car"])
condition.charge = func(cost: int, reason: String) -> bool:
	return wallet.try_spend(cost)          # return false to refuse; unset means free
garage.money_text = func() -> String: return "$%d" % wallet.money
```

**Enemies, weapons, explosions**

```gdscript
condition.damage_at(hit_position, 0.3)     # world position, damage 0 to 1, optional radius
condition.damage(&"radiator", 0.5)         # one part
condition.why_no_start().is_empty()        # false when the engine cannot run
```

**Buildings, missions, menus**

```gdscript
var garage: CarGarage = preload("res://addons/car_garage/garage/car_garage.tscn").instantiate()
add_child(garage)                          # needs about 4 x 5 m of floor and 3 m of height
garage.open(car)                           # no need to drive in
garage.close()                             # false if the car has no wheels to stand on
```

Every garage is in the group `car_garage`.

| Signal | On | When |
|---|---|---|
| `part_changed(id)` | condition | a part wore by 2%, or came off, went on or was mended |
| `part_removed(id)`, `part_fitted(id)` | condition | |
| `part_restored(id, cost)` | condition | repaired or replaced |
| `part_broke(id)` | condition | reached 0% |
| `opened(car)`, `closed(car)` | garage | work starts and ends |
| `car_waiting(car)` | garage | a car stopped on the lift, or left (`null`); use it for a prompt |
| `cannot_leave(missing)` | garage | parts the car needs to stand up are off |

## What worn parts do

Parts work fully down to 80%, then fade. Missing counts as 0%.

| Part | Effect |
|---|---|
| Pistons, head, block, air filter, exhaust | less power |
| Battery, fuel tank | no start at 0% |
| Alternator | battery slowly goes flat |
| Radiator | engine overheats: less power and fast wear |
| Clutch | slips; gearbox changes gear slowly; no drive if either is off |
| Differential, driveshaft | less lock, or no drive |
| Pads, discs | longer stopping distance, front and rear worked out separately |
| Wheels | less grip; the tyre bursts at 0% |
| Springs and dampers, control arms | bouncing, less grip |
| Steering rack | slower steering with less lock |

`wear_scale` and `crash_scale` on `CarCondition` set how fast things wear and break.
While a car has a `CarCondition`, it switches that car's `CrashDamage` node off and handles
crashes itself, part by part. To change the car's tuning, call `car.use_tuning()` as usual.

## Change it

- **Parts, prices, bolts and what blocks what:** `parts/car_part_catalog.gd`.
- **Part shapes:** `parts/car_parts_rig.gd`. They are built in code from the wheel positions, so
  they fit other cars. The layout is front engine, rear-wheel drive, whatever the tuning says.
- **Your own car model:** any mesh works. Meshes under the wheel nodes become the wheel part,
  except ones with disc, brake, caliper or pad in the name, which are hidden. A mesh named
  `Engine` marks where the engine goes. A mesh named `BodyHood` opens.
- **View radius:** set `view_radius` on the garage to stay inside your walls.

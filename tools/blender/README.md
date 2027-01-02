# Vehicle asset processing

Separate from the game: nothing here is imported or exported by Godot (`.gdignore`),
and no result is committed automatically.

## Run it
1. Put the source archive (ZIP, nested ZIPs allowed, or `.zip.001`, `.zip.002` parts)
   or GLB files in `assets_src/vehicles/`. In a public repository everyone can download them.
2. GitHub > Actions > "Process vehicle assets" > Run workflow.
3. Download the `Vehicle_Overhaul` artifact.

With no source files, or with "selftest" ticked, it processes a made-up test car.

## What it does
Turns vehicles to face Godot's forward (-Z), centres wheel pivots, removes degenerate and
duplicate faces, merges identical materials, limits textures to 1024/512/256 px, splits
lamp materials into named objects, builds LOD0/1/2, re-opens and checks every file, renders
previews and imports the results with Godot 4.3.

Models of 1,500 triangles or fewer keep full geometry in every LOD.

## Interiors (`interior.py`, low-poly, only where something is missing)
- See-through cabins keep their seats and dashboard. LOD0 gains an instrument cluster
  (speedometer, fuel, gear, warning lamps; no rev counter), gear selector, handbrake,
  mirror and handles, and the modelled steering wheel becomes a `SteeringWheel` object.
- Painted windows on a closed body: `<name>_FP.glb` holds a copy of the body and windows cut open, with lining and interior. In first person, show it instead of the vehicle's body and window nodes.
  Show it (and hide the exterior) only in the first-person camera.
- Handlebar vehicles get gauges placed for the rider (the tuk-tuk also mirrors and levers); the race car and dragster get a driver display.
- LOD1 and LOD2 carry the same refitted cabin, without the small items, so nothing jumps when levels swap.
- `driver_eye` in the report is a suggested first-person camera position (Godot axes).
  Check it in the game; low roofs leave little headroom.

## What it does not do
It does not add missing lights or remove hidden geometry, and it does not connect gauges,
needles or wheels to gameplay.

## Switching LODs in Godot (later, not done here)
Turn off "Generate LODs" on import and use `visibility_range_begin/end` per LOD,
for example LOD0 0-25 m, LOD1 25-70 m, LOD2 from 70 m.

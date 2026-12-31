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

## What it does not do
It does not model interiors, gauges, steering wheels or missing lights, and it does not
remove hidden geometry. The report states this per vehicle.

## Switching LODs in Godot (later, not done here)
Turn off "Generate LODs" on import and use `visibility_range_begin/end` per LOD,
for example LOD0 0-25 m, LOD1 25-70 m, LOD2 from 70 m.

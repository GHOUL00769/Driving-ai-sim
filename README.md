# Driving Sim

A free-roam 3D driving simulator for Android (cars and motorcycles), built with
**Godot 4.3** and compiled to an APK by **GitHub Actions**. No PC or Android Studio
is needed to build.

## Get the APK

1. Open the **Actions** tab of this repository.
2. Open the latest **Build Android APK** run (it runs on every push to `main`).
3. Download the **DrivingSim** artifact and unzip it to get `DrivingSim.apk`.
4. Copy the APK to your phone and install it. Android will ask you to allow installs
   from your file manager or browser; allow it for that app.

A green check means the APK was built and exported successfully. A red X means the build
failed; open the run log to see the error.

## Features

- Cars (rear-wheel drive, front steering, handbrake, speed limiter) and motorcycles
  (speed-dependent steering, body lean).
- Free-roam world: about 8 km across with a city, four villages, farmland, forest, a lake and a
  mountain pass, joined by roads. Terrain streams in as 200 m chunks.
- Weather: sunny, cloudy, rain, snow and fog. The car has less grip in rain and snow. Rain and snow are GPU particles, fog density changes,
  the ground and road surfaces change.
- Day/night cycle: the sun moves across the sky, the sky and ambient light change, and
  headlights switch on at night.
- Procedural engine tone and weather ambience, so no audio assets are needed.
- First-person and third-person cameras.
- Low-end settings: Compatibility renderer (OpenGL ES 3), no MSAA, real-time shadows off,
  32-bit and 64-bit ARM, and fog hides distant terrain.

## Controls

| Action | Phone (touch) | Keyboard (desktop testing) |
|---|---|---|
| Throttle | GAS button | W / Up |
| Brake (press again when stopped to reverse) | BRAKE button | S / Down |
| Steer | LEFT / RIGHT buttons | A / D or Left / Right |
| Handbrake | HAND button | Space |
| Camera | CAMERA button | C |
| Weather | WEATHER button | R |
| Next time of day | TIME button | T |
| Switch vehicle | VEHICLE button | V |
| Graphics Low / Medium / High | GFX button | G |

## Project layout

```
project.godot            Godot project settings (renderer, orientation)
export_presets.cfg       Android export preset named "Android"
scenes/Main.tscn         Root scene; scripts/main.gd builds everything else
scripts/
  main.gd                Bootstraps the world, input map, vehicle switching
  world_data.gd          Road network, terrain height, regions
  chunk_builder.gd       Per-chunk terrain, roads and scenery (threaded)
  scenery.gd             Shared trees, buildings and props
  world_builder.gd       Chunk streaming, horizon mesh, lake
  car.gd                 VehicleBody3D car
  motorcycle.gd          CharacterBody3D motorcycle
  camera_rig.gd          First/third-person camera
  weather_system.gd      Rain, snow, fog, ground and road changes
  day_night_cycle.gd     Sun, sky, ambient light, night detection
  engine_sound.gd        Procedural engine audio
  ambience_sound.gd      Procedural weather audio
  hud.gd                 Status text and multi-touch controls
.github/workflows/android-build.yml   CI build that produces the APK
```

## Build details

The workflow:

1. Installs Java 17 and the Android build-tools (34.0.0) and platform (34).
2. Downloads the Godot 4.3-stable Linux binary and its export templates.
3. Generates a self-signed keystore (sufficient for sideloading, not for the Play Store).
4. Runs `godot --headless --import` and then `godot --headless --export-release "Android"`.
5. Uploads the APK as a workflow artifact and fails the run if the APK is missing or empty.

The package id is `com.example.drivingsim`. Change `package/unique_name` in
`export_presets.cfg` before publishing anything.

## Limitations (please read)

- **Driving feel is not yet tuned.** The car suspension, grip and engine values are
  reasonable starting points, but they have not been tested on a device. Expect to tune
  them on real hardware.
- **Realism is limited by low-end targets.** The Compatibility renderer does not offer
  screen-space reflections, real-time global illumination or high-quality shadows. The look
  is stylised-realistic rather than photoreal.
- Traffic, pedestrians and AI drivers are not implemented yet.
- Only trees close to roads have collision.
- **ARM phones only** (`armeabi-v7a` and `arm64-v8a`).
- **Debug build only.** A Play Store release needs a release keystore (see below).

## Next steps

- Verify the first CI build and fix any export errors it reports.
- Tune car handling and engine sound on a real phone.
- Add a real road network (intersections, more roads) and traffic.
- Add a release build with your own keystore for Play Store distribution.

## Release signing (optional, later)

Only needed for Play Store builds. Do not commit keystores. Create a keystore on your
own machine and store it and its passwords as GitHub Actions secrets. Then add a release
step that sets `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `..._USER` and `..._PASSWORD` and
runs `--export-release "Android"`. Ask for this step when you need it.

## Performance

The LOW preset (default) lights the world per vertex, renders 3D at 55% scale and
hides wet-road reflection streaks. Rain and snow are animated in a shader. The
small "cpu ms" figure next to the FPS counter is the game logic and physics time.

## Main menu

`scenes/MainMenu.tscn` (code in `scripts/menu/`) is the start screen: a live 3D
showroom with Play, Garage, Statistics, Settings and About. Android's Back button
returns there from the game. The garage figures are measured with the game's own
physics (`tests/measure.gd`); if you change vehicle tuning, update
`scripts/menu/vehicle_catalog.gd` or the build fails.

## Saving

Everything is stored in one file (`scripts/save_game.gd`): `user://save.dat`,
with `save.bak` as the previous copy. It autosaves every 15 seconds while
driving, when you switch vehicle or return to the menu, when settings change and
when the app is left. Fields for cash, XP, fuel, damage and missions are
reserved for later stages and are not used yet. Uninstalling the app deletes
the save.


## Gearbox

Both vehicles top out at 120 km/h. The sedan has 5 gears and the motorcycle 6.
Choose AUTOMATIC or MANUAL in Settings, or in the gear panel while driving.
The round gear button above the handbrake opens that panel, with RPM and the
+ and − buttons (keyboard: E and Q; M changes mode).
Per-vehicle ratios and RPM limits are in `scripts/transmission.gd`.

## Damage

Hitting something faster than about 14 km/h damages the vehicle you are riding;
the harder the hit, the more. Damage lowers power, top speed, brakes and
steering, but never stops a vehicle from driving. It is saved, shown beside the
vehicle's name while driving and as "Condition" in the garage. Repair shops are
not built yet.

## Fuel

The sedan holds 45 L and the motorcycle 12 L, good for roughly 35 to 45 km of
steady driving. Hard acceleration, hills, soft ground and damage use more. The
level is shown under the speed and saved. With an empty tank the engine stops;
once the vehicle is nearly still, TOW TO STATION takes it to the nearest pumps. Ranges are set in
`scripts/fuel_tank.gd`.

## Fuel stations and repair garages

Five stations stand beside countryside and lake roads. Stop next to a pump to
REFUEL, or inside the open repair bay for GARAGE. Both cost cash. When fuel is low the screen shows the way to the nearest one.

## Cash

You start with $500 and earn $15 for each kilometre of road driven at 15 km/h
or more. Only ground you have not covered in roughly the last 3 km pays, so
circles and driving back and forth earn nothing. Fuel costs $1.50 a litre; a
repair costs up to $600, by damage. With no money and an almost empty tank the
pumps give a little fuel free. Prices are set in `scripts/wallet.gd` and
`scripts/drive_earnings.gd`.

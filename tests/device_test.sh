#!/bin/bash
# Installs the 32-bit ARM code on an Android 11 emulator, then really runs the
# game: start, drive, leave and come back, read memory and the log.
PKG=com.example.drivingsim
fail=0
check() { if eval "$2"; then echo "PASS [device] $1"; else echo "FAIL [device] $1"; fail=1; fi; }
shot() {
  adb exec-out screencap -p > "$1.png"
  convert "$1.png" -resize 480x -quality 70 "$1.jpg" && echo "SHOT $1 $(base64 -w0 "$1.jpg")"
}

adb shell settings put secure immersive_mode_confirmations confirmed
tap() { adb shell input tap $((W * $1 / 1000)) $((H * $2 / 1000)); sleep ${3:-3}; }
gas() { adb shell input swipe $((W * 917 / 1000)) $((H * 860 / 1000)) $((W * 917 / 1000)) $((H * 860 / 1000)) $1; }
launch() { adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 > /dev/null; sleep ${1:-25}; }
screen_size() {
  adb exec-out screencap -p > size.png
  read -r W H < <(python3 -c 'import struct;d=open("size.png","rb").read(24);print(*struct.unpack(">II",d[16:24]))')
}
# Prints one value from the save file on the device (needs adb root).
saved() {
  adb shell cat /data/data/$PKG/files/save.dat | tail -n +2 |
    python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"
}
adb root > /dev/null; adb wait-for-device; sleep 5

# Update over the previous release: its settings and statistics must survive.
if [ -f previous/DrivingSim.apk ]; then
  check "previous release installs" "adb install --abi armeabi-v7a previous/DrivingSim.apk"
  launch; screen_size
  tap 128 469 45                             # PLAY
  gas 12000; sleep 3
  tap 692 79                                 # graphics LOW -> MEDIUM
  adb shell input keyevent KEYCODE_BACK; sleep 8
  adb shell am force-stop $PKG
  OLD_DISTANCE=$(saved "d['vehicles']['sedan']['distance']")
  echo "INFO old version recorded ${OLD_DISTANCE} m"
  check "new release installs over the previous one" "adb install -r --abi armeabi-v7a DrivingSim.apk"
  launch
  shot device_updated
  check "distance survives the update" "[ \"\$(saved \"abs(d['vehicles']['sedan']['distance']-${OLD_DISTANCE:-0})<0.1 and ${OLD_DISTANCE:-0}>5\")\" = True ]"
  check "graphics setting survives the update" "[ \"\$(saved \"d['settings']['graphics']\")\" = 1 ]"
  adb uninstall $PKG > /dev/null
else
  echo "INFO previous release not available; update test skipped"
fi

check "APK installs" "adb install --abi armeabi-v7a DrivingSim.apk"
adb shell dumpsys package $PKG | grep -E "primaryCpuAbi|versionName|targetSdk" | sed 's/^ */INFO /'
check "runs the 32-bit ARM code" "adb shell dumpsys package $PKG | grep -q 'primaryCpuAbi=armeabi-v7a'"
adb logcat -c
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 > /dev/null
sleep 25
check "main menu running 25 s after start" "adb shell pidof $PKG > /dev/null"
shot device_menu
read -r W H < <(python3 -c 'import struct;d=open("device_menu.png","rb").read(24);print(*struct.unpack(">II",d[16:24]))')
tap 128 593; shot device_garage            # GARAGE
tap 394 900 5; shot device_garage_next     # next vehicle
adb shell input swipe $((W * 300 / 1000)) $((H * 450 / 1000)) $((W * 480 / 1000)) $((H * 450 / 1000)) 600
sleep 1; shot device_garage_rotated
tap 833 887; tap 90 900                    # SELECT, BACK
tap 128 469 45                             # PLAY
check "PLAY reaches the game" "adb shell pidof $PKG > /dev/null"
shot device_start
# Hold the GAS button (bottom right).
adb shell input swipe $((W * 917 / 1000)) $((H * 860 / 1000)) $((W * 917 / 1000)) $((H * 860 / 1000)) 15000
shot device_driving
check "still running after driving" "adb shell pidof $PKG > /dev/null"
adb shell dumpsys meminfo $PKG | grep -E "TOTAL( PSS)?:? " | head -1 | sed 's/^ */INFO memory (emulator, KB): /'
adb shell input keyevent KEYCODE_HOME
sleep 5
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 > /dev/null
sleep 10
check "survives leaving and returning" "adb shell pidof $PKG > /dev/null"
shot device_resumed
# Exercise the rest: rain, night, motorcycle, every graphics level, first person.
GFX=692; VEHICLE=765; TIME=831; WEATHER=900; CAMERA=962; TOP=79
tap $WEATHER $TOP; tap $WEATHER $TOP
tap $TIME $TOP; tap $TIME $TOP; tap $TIME $TOP
sleep 10; shot device_rain_night
tap $VEHICLE $TOP
adb shell input swipe $((W * 917 / 1000)) $((H * 860 / 1000)) $((W * 917 / 1000)) $((H * 860 / 1000)) 10000
shot device_bike
tap $GFX $TOP; sleep 15; shot device_medium
tap $GFX $TOP; sleep 20; shot device_high
tap $CAMERA $TOP; sleep 10; shot device_first_person
check "still running after all modes" "adb shell pidof $PKG > /dev/null"
# Manual gears: tap the gear display, change up twice, drive.
tap 500 290; tap 825 493 1; tap 825 493 1
shot device_manual
check "gear display switches to manual and it is saved" "[ \"\$(saved \"d['settings']['transmission']\")\" = manual ]"
gas 4000
check "still running after manual driving" "adb shell pidof $PKG > /dev/null"
# Back to the menu with Android's Back button, then look at the other screens.
adb shell input keyevent KEYCODE_BACK; sleep 10
check "Back returns to the menu without quitting" "adb shell pidof $PKG > /dev/null"
shot device_menu_again
tap 128 901; shot device_about; tap 90 900
tap 128 799; shot device_settings; tap 90 900
tap 128 696; shot device_statistics
# Force-close the app mid-game, reopen it, and compare what comes back.
screen_size
tap 90 900                                   # leave STATISTICS
tap 128 469 45                               # PLAY
gas 8000; sleep 8
adb shell input keyevent KEYCODE_HOME; sleep 6
WHERE="','.join(str(round(c,1)) for c in d['world']['position'])"
BEFORE=$(saved "$WHERE"); VEH=$(saved "d['world']['vehicle']"); DIST=$(saved "round(sum(v['distance'] for v in d['vehicles'].values()))")
adb shell am force-stop $PKG
launch
check "starts again after a force-close" "adb shell pidof $PKG > /dev/null"
tap 128 469 45; shot device_restored
adb shell input keyevent KEYCODE_BACK; sleep 8
AFTER=$(saved "$WHERE")
echo "INFO saved before closing: $VEH at $BEFORE, $DIST m driven; after reopening: $AFTER"
check "position survives a force-close" "python3 -c \"a=[$BEFORE];b=[$AFTER];exit(0 if sum((x-y)**2 for x,y in zip(a,b))**.5<2 else 1)\""
check "manual gearbox survives a force-close" "[ \"\$(saved \"d['settings']['transmission']\")\" = manual ]"
check "vehicle and distance survive" "[ \"\$(saved \"d['world']['vehicle']\")\" = '$VEH' ] && [ \"\$(saved \"round(sum(v['distance'] for v in d['vehicles'].values()))>=$DIST\")\" = True ]"
adb logcat -d > logcat.txt
grep -E "SCRIPT ERROR|SHADER ERROR|Program linking failed|GL_MAX|FATAL EXCEPTION|Fatal signal|E godot" logcat.txt | head -20 | sed 's/^/INFO log: /'
check "no crash or script error in the log" "! grep -qE 'SCRIPT ERROR|SHADER ERROR|Program linking failed|FATAL EXCEPTION|Fatal signal.*(drivingsim|GLThread|VkThread)' logcat.txt"
# A crash at start-up may happen only now and then, so start many times.
starts() {
  local crashed=0
  for i in $(seq 1 25); do
    adb shell am force-stop $PKG; adb logcat -c; launch 9
    if ! adb shell pidof $PKG > /dev/null; then
      crashed=$((crashed + 1))
      if [ $crashed = 1 ]; then adb logcat -d -b crash | grep -E "Fatal signal| F DEBUG" | head -40 | sed 's/^/INFO crash: /' >&2; fi
    fi
  done
  echo $crashed
}
NEW=$(starts)
echo "INFO this build: $NEW of 25 starts crashed"
check "no crash in 25 starts" "[ $NEW = 0 ]"
if [ -f previous/DrivingSim.apk ]; then
  adb uninstall $PKG > /dev/null; adb install --abi armeabi-v7a previous/DrivingSim.apk > /dev/null
  echo "INFO previous release (0.10.0): $(starts) of 25 starts crashed"
fi
echo "RESULT failures=$fail"
exit $fail

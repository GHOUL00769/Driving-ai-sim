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
check "APK installs" "adb install --abi armeabi-v7a DrivingSim.apk"
adb shell dumpsys package $PKG | grep -E "primaryCpuAbi|versionName|targetSdk" | sed 's/^ */INFO /'
check "runs the 32-bit ARM code" "adb shell dumpsys package $PKG | grep -q 'primaryCpuAbi=armeabi-v7a'"
adb logcat -c
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 > /dev/null
sleep 25
check "main menu running 25 s after start" "adb shell pidof $PKG > /dev/null"
shot device_menu
read -r W H < <(python3 -c 'import struct;d=open("device_menu.png","rb").read(24);print(*struct.unpack(">II",d[16:24]))')
tap() { adb shell input tap $((W * $1 / 1000)) $((H * $2 / 1000)); sleep ${3:-3}; }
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
# Back to the menu with Android's Back button, then look at the other screens.
adb shell input keyevent KEYCODE_BACK; sleep 10
check "Back returns to the menu without quitting" "adb shell pidof $PKG > /dev/null"
shot device_menu_again
tap 128 901; shot device_about; tap 90 900
tap 128 799; shot device_settings; tap 90 900
tap 128 696; shot device_statistics
adb logcat -d > logcat.txt
grep -E "SCRIPT ERROR|SHADER ERROR|Program linking failed|GL_MAX|FATAL EXCEPTION|Fatal signal|E godot" logcat.txt | head -20 | sed 's/^/INFO log: /'
check "no crash or script error in the log" "! grep -qE 'SCRIPT ERROR|SHADER ERROR|Program linking failed|FATAL EXCEPTION|Fatal signal.*(drivingsim|GLThread|VkThread)' logcat.txt"
echo "RESULT failures=$fail"
exit $fail

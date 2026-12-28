#!/bin/bash
P=com.wsnex.nexgrabapp; L=/tmp/lc.txt; OUT=/tmp/result.txt; : > $OUT
adb root; sleep 3; adb wait-for-device; adb install -r -g $1 || exit 1
D=/sdcard/Android/data/$P/files; adb shell mkdir -p $D; for v in wide tall ghuma; do adb push /tmp/srv/$v.mp4 $D/ >/dev/null; done; adb shell chmod -R 777 $D
adb shell dumpsys deviceidle whitelist +$P >/dev/null; adb shell cmd uimode night yes >/dev/null; adb shell settings put system accelerometer_rotation 0; adb shell settings put system user_rotation 0
adb logcat -c; adb logcat -v time > $L &
adb shell am start -n $P/com.wsnex.nexgrab.MainActivity >/dev/null
n=0
for i in $(seq 300); do
  l=$(grep -oE 'NXC (SHOT|TAP) .*' $L | sed -n "$((n+1))p" | tr -d '\r')
  if [ -n "$l" ]; then n=$((n+1)); set -- $l
    if [ "$2" = TAP ]; then adb shell input tap $3 $4; else s=$3; adb exec-out screencap -p > /tmp/shot$s.png
      echo "$l => $(adb shell dumpsys window displays | grep -oE 'cur=[0-9x]+' | head -1) $(adb shell dumpsys activity activities | grep -oE 'mLastReportedConfiguration.*|requestedOrientation=[A-Z_0-9-]+' | grep -oE 'requestedOrientation=.*' | head -1) $(adb shell dumpsys activity activities | grep -m1 topResumed | tr -d '\r')" >> $OUT; fi; continue; fi
  grep -q 'NXC KHATAM' $L && break; sleep 0.5; done
grep -o 'NXC .*' $L >> $OUT; grep -E "E/AndroidRuntime|FATAL| E/flutter" $L | tail >> $OUT

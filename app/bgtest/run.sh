#!/bin/bash
P=com.wsnex.nexgrabapp; L=/tmp/lc.txt; OUT=/tmp/result.txt; : > $OUT
adb root; sleep 3; adb wait-for-device; adb install -r -g $1 || exit 1
A=$(adb shell "ls -S /system/app/*/*.apk | tail -1" | tr -d '\r'); echo "namoona apk $A" >> $OUT; adb pull $A /tmp/srv/namoona.apk >/dev/null
adb shell cmd uimode night yes >/dev/null; adb logcat -c; adb logcat -v time > $L &
adb shell am start -n $P/com.wsnex.nexgrab.MainActivity >/dev/null
n=0
for i in $(seq 420); do
  l=$(grep -o 'NXC SHOT .*' $L | sed -n "$((n+1))p" | tr -d '\r')
  if [ -n "$l" ]; then n=$((n+1)); sleep 1; adb exec-out screencap -p > /tmp/shot$n.png
    echo "$l => $(adb shell dumpsys activity activities | grep -m1 -E 'topResumedActivity|mResumedActivity' | tr -d '\r')" >> $OUT
    adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb shell cat /sdcard/u.xml | grep -oE 'text="[^"]+"' | head -40 | tr '\n' ' ' >> $OUT; echo >> $OUT
    [[ "$l" == *BACK* ]] && adb shell am start -n $P/com.wsnex.nexgrab.MainActivity >/dev/null; fi
  grep -q 'NXC KHATAM' $L && break; sleep 1; done
grep -o 'NXC .*' $L >> $OUT
echo "--- share list" >> $OUT; adb shell "cmd package query-activities --brief -a android.intent.action.SEND -t text/plain" | grep -i nexgrab >> $OUT
adb shell dumpsys shortcut | grep -A12 "Package: $P" | head -40 >> $OUT; adb shell dumpsys shortcut | grep -iE "ShareTarget|LINK" | head >> $OUT
adb shell am start -a android.intent.action.SEND -t text/plain --es android.intent.extra.TEXT "http://10.0.2.2:8099/v.mp4" --es android.intent.extra.shortcut.ID grab -n $P/com.wsnex.nexgrab.MainActivity >/dev/null; sleep 7; adb exec-out screencap -p > /tmp/shot6.png
grep -E 'AndroidRuntime|FATAL|MissingPlugin| E/flutter' $L | tail -25 >> $OUT

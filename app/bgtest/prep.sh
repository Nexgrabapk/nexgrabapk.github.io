#!/bin/bash
set -e
which ffmpeg >/dev/null || (sudo apt-get update -qq; sudo apt-get install -y -qq ffmpeg >/dev/null)
mkdir -p /tmp/srv && cd /tmp/srv
ffmpeg -v error -y -f lavfi -i testsrc=s=640x360:r=15:d=120 -pix_fmt yuv420p -c:v libx264 -preset ultrafast -movflags +faststart wide.mp4
ffmpeg -v error -y -f lavfi -i testsrc=s=360x640:r=15:d=120 -pix_fmt yuv420p -c:v libx264 -preset ultrafast -movflags +faststart tall.mp4
ffmpeg -v error -y -display_rotation 90 -i tall.mp4 -c copy -movflags +faststart ghuma.mp4 || true
ls -la
(python3 -m http.server 8099 > /tmp/server.txt 2>&1 &)
sleep 1

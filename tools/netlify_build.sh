#!/usr/bin/env bash
# Netlify build: latest app files GitHub Releases se docs/files mein, aur download links unki taraf.
set -e
REL="https://github.com/Nexgrabapk/nexgrabapk.github.io/releases/latest/download"
mkdir -p docs/files
for f in NexGrab-Android.apk NexGrab-Android-arm64.apk NexGrab-Android-arm32.apk NexGrab-Windows-Setup.exe NexGrab-Extension.zip; do
  echo "Downloading $f"
  curl -fsSL --retry 3 -o "docs/files/$f" "$REL/$f" || echo "WARN: $f nahi mili"
done
ls -la docs/files
# Is copy par download links apni hi site se
sed -i "s#$REL/#files/#g" docs/*.html

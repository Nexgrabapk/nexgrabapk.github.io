# NexGrab

Video downloader by **WSNex** — link paste karo, video grab karo.

## Website
**https://nexgrabapk.github.io/nexgrab-app/** — online downloader (YouTube, Instagram, TikTok, Facebook, VPN/Tor links)

## Download
Latest APK: **[Releases](../../releases/latest)**
- `NexGrab-vX.Y.Z-arm64.apk` — zyada tar phones (chhoti file)
- `NexGrab-vX.Y.Z.apk` — har phone par chalti hai

## Features
- YouTube, Instagram, Facebook, TikTok, X, Pinterest, Vimeo + koi bhi direct file link
- Quality: Best / 1080p / 720p / 480p / 360p / MP3
- Share → NexGrab se link seedha app mein
- Download ki hui file WhatsApp / Telegram par Share
- In-app Update (GitHub Releases se)

## Folders
- `app/` — Flutter Android app
- `server/` — download server (Hugging Face Space: WSNex/nexgrab-api), Tor ke saath
- `docs/` — website (GitHub Pages); `python tools/build_site.py` se banti hai
- `.github/workflows/build-apk.yml` — GitHub khud APK banata hai

## Naya version
1. `app/pubspec.yaml` mein `version:` aur `app/lib/config.dart` mein `appVersion` badlo
2. Actions → **Build NexGrab APK** → **Run workflow**
3. APK Releases mein aa jayegi, aur purani app mein **Update** button aa jayega

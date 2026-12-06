---
title: NexGrab API
emoji: ⚡
colorFrom: blue
colorTo: purple
sdk: docker
app_port: 7860
pinned: false
---

# NexGrab API (WSNex)

NexGrab Android app ka download server.

- `GET /api/info?url=...`
- `GET /api/download?url=...&q=best|1080|720|480|360|audio`
- `GET /api/app/version` (in-app update ke liye — `version.json` edit karein)

Instagram ke login/18+ videos ke liye: Settings → Variables and secrets → **New secret** → naam `COOKIES`,
value mein cookies.txt ka poora text.

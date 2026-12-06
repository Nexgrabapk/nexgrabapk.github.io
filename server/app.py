"""
NexGrab API  (Hugging Face Space: WSNex/nexgrab-api)
-----------------------------------------------------
GET /                      -> status
GET /api/info?url=...      -> title, thumbnail, qualities
GET /api/download?url=&q=  -> file (best | 1080 | 720 | 480 | 360 | audio)
GET /api/app/version       -> latest Android app version (version.json)

Instagram 18+ / login wale videos ke liye: Space ke "Secrets" mein
COOKIES naam ka secret banao aur usmein NexGrab ke Instagram account ka
cookies.txt (Netscape format) paste kar do. Cookies sirf server par rehti hain.
"""
import json
import os
import re
import shutil
import tempfile
import time
from urllib.parse import quote

import yt_dlp
from fastapi import FastAPI, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse
from starlette.background import BackgroundTask

APP_VERSION = "1.0.0"
HERE = os.path.dirname(os.path.abspath(__file__))

app = FastAPI(title="NexGrab API", version=APP_VERSION)
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])

_COOKIE_FILE = None


def cookie_file():
    """COOKIES secret ko ek dafa file mein likh deta hai."""
    global _COOKIE_FILE
    if _COOKIE_FILE and os.path.exists(_COOKIE_FILE):
        return _COOKIE_FILE
    data = os.environ.get("COOKIES", "").strip()
    if not data:
        p = os.path.join(HERE, "cookies.txt")
        return p if os.path.exists(p) else None
    path = os.path.join(tempfile.gettempdir(), "nexgrab_cookies.txt")
    with open(path, "w", encoding="utf-8") as f:
        f.write(data + "\n")
    _COOKIE_FILE = path
    return path


def base_opts():
    o = {
        "quiet": True,
        "no_warnings": True,
        "noplaylist": True,
        "socket_timeout": 30,
        "retries": 3,
        "http_headers": {"User-Agent": "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/124 Mobile Safari/537.36"},
    }
    cf = cookie_file()
    if cf:
        o["cookiefile"] = cf
    proxy = os.environ.get("PROXY", "").strip()
    if proxy:
        o["proxy"] = proxy
    return o


def platform_of(url: str, extractor: str = "") -> str:
    u = url.lower()
    for key, name in [
        ("youtu", "YouTube"), ("instagram", "Instagram"), ("facebook", "Facebook"),
        ("fb.watch", "Facebook"), ("tiktok", "TikTok"), ("twitter", "X / Twitter"),
        ("x.com", "X / Twitter"), ("pinterest", "Pinterest"), ("vimeo", "Vimeo"),
        ("dailymotion", "Dailymotion"),
    ]:
        if key in u:
            return name
    return extractor or "Web"


def fmt_duration(sec):
    if not sec:
        return ""
    sec = int(sec)
    h, r = divmod(sec, 3600)
    m, s = divmod(r, 60)
    return f"{h}:{m:02d}:{s:02d}" if h else f"{m}:{s:02d}"


def fmt_size(b):
    if not b:
        return None
    for unit in ["B", "KB", "MB", "GB"]:
        if b < 1024:
            return f"{b:.0f} {unit}" if unit == "B" else f"{b:.1f} {unit}"
        b /= 1024
    return f"{b:.1f} TB"


def clean_error(e: Exception) -> str:
    msg = str(e)
    msg = re.sub(r"\x1b\[[0-9;]*m", "", msg).replace("ERROR: ", "")
    low = msg.lower()
    if "login" in low or "private" in low or "cookies" in low:
        return "Yeh video private / login wala hai. Server par cookies lagani hongi."
    if "unsupported url" in low:
        return "Yeh link support nahi hota."
    if "429" in low or "rate" in low:
        return "Site ne zyada requests ki wajah se roka hai, thori der baad try karein."
    return msg[:300]


@app.get("/")
def root():
    return {"name": "NexGrab API", "by": "WSNex", "version": APP_VERSION, "status": "online"}


@app.get("/api/info")
def info(url: str = Query(..., min_length=8)):
    try:
        with yt_dlp.YoutubeDL(base_opts()) as ydl:
            d = ydl.extract_info(url, download=False)
    except Exception as e:  # noqa
        raise HTTPException(400, clean_error(e))
    if d.get("_type") == "playlist" and d.get("entries"):
        d = next((x for x in d["entries"] if x), d)

    heights = {}
    for f in d.get("formats") or []:
        h = f.get("height")
        if not h or f.get("vcodec") in (None, "none"):
            continue
        size = f.get("filesize") or f.get("filesize_approx") or 0
        heights[h] = max(heights.get(h, 0), size)

    qualities = [{"id": "best", "label": "Best"}]
    top = max(heights) if heights else 0
    for target in (1080, 720, 480, 360):
        if top >= target - 60:
            near = [h for h in heights if h <= target + 60]
            size = heights.get(max(near), 0) if near else 0
            qualities.append({"id": str(target), "label": f"{target}p", "size": fmt_size(size)})
    qualities.append({"id": "audio", "label": "MP3 Audio"})

    thumb = d.get("thumbnail") or ""
    if not thumb and d.get("thumbnails"):
        thumb = d["thumbnails"][-1].get("url", "")

    return {
        "title": d.get("title") or "Video",
        "thumbnail": thumb,
        "uploader": d.get("uploader") or d.get("channel") or "",
        "duration": fmt_duration(d.get("duration")),
        "platform": platform_of(url, d.get("extractor_key", "")),
        "qualities": qualities,
    }


def safe_name(s: str) -> str:
    s = re.sub(r'[\\/:*?"<>|\r\n\t]+', " ", s or "").strip()
    s = re.sub(r"\s+", " ", s)
    return (s[:90] or f"NexGrab_{int(time.time())}")


@app.get("/api/download")
def download(url: str = Query(..., min_length=8), q: str = "best"):
    tmp = tempfile.mkdtemp(prefix="nx_")
    opts = base_opts()
    opts["outtmpl"] = os.path.join(tmp, "%(title).80s.%(ext)s")
    if q == "audio":
        opts["format"] = "bestaudio/best"
        opts["postprocessors"] = [{"key": "FFmpegExtractAudio", "preferredcodec": "mp3", "preferredquality": "192"}]
    else:
        cap = "" if q in ("best", "") else f"[height<={int(q)}]" if q.isdigit() else ""
        opts["format"] = (
            f"bestvideo{cap}[ext=mp4]+bestaudio[ext=m4a]/bestvideo{cap}+bestaudio/best{cap}/best"
        )
        opts["merge_output_format"] = "mp4"
    try:
        with yt_dlp.YoutubeDL(opts) as ydl:
            d = ydl.extract_info(url, download=True)
            title = d.get("title") or "video"
    except Exception as e:  # noqa
        shutil.rmtree(tmp, ignore_errors=True)
        raise HTTPException(400, clean_error(e))

    files = [os.path.join(tmp, f) for f in os.listdir(tmp)]
    files = [f for f in files if os.path.isfile(f) and not f.endswith((".part", ".ytdl"))]
    if not files:
        shutil.rmtree(tmp, ignore_errors=True)
        raise HTTPException(500, "File tayyar nahi ho saki.")
    path = max(files, key=os.path.getsize)
    ext = os.path.splitext(path)[1] or (".mp3" if q == "audio" else ".mp4")
    name = safe_name(title) + ext
    ascii_name = name.encode("ascii", "ignore").decode() or f"NexGrab{ext}"
    headers = {
        "Content-Disposition": f"attachment; filename=\"{ascii_name}\"; filename*=UTF-8''{quote(name)}"
    }
    return FileResponse(
        path,
        media_type="audio/mpeg" if ext == ".mp3" else "application/octet-stream",
        headers=headers,
        background=BackgroundTask(shutil.rmtree, tmp, True),
    )


@app.get("/api/app/version")
def app_version():
    p = os.path.join(HERE, "version.json")
    try:
        with open(p, encoding="utf-8") as f:
            return json.load(f)
    except Exception:  # noqa
        return {"version": "1.0.0", "apk_url": "", "notes": ""}

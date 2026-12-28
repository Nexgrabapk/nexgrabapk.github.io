import mimetypes
"""
NexGrab API  (Hugging Face Space: WSNex/nexgrab-api)
-----------------------------------------------------
GET /                      -> status
GET /api/info?url=...      -> title, thumbnail, qualities
GET /api/download?url=&q=  -> file (best | 1080 | 720 | 480 | 360 | audio)
GET /api/app/version       -> latest Android app version (version.json)

VPN / Tor: jo video sirf kisi aur mulk mein chalti hai (geo-block), server pehle seedha
try karta hai, fail ho to Tor network se dobara. .onion links hamesha Tor se jaate hain.
Tor container ke andar chalta hai (start.sh). Band karna ho to Space secret: TOR=0

Instagram 18+ / login wale videos ke liye: Space ke "Secrets" mein
COOKIES naam ka secret banao aur usmein NexGrab ke Instagram account ka
cookies.txt (Netscape format) paste kar do. Cookies sirf server par rehti hain.
"""
import json
import os
import re
import shutil
import subprocess
import tempfile
import time
from urllib.parse import quote

from urllib.parse import urlparse

import yt_dlp
from fastapi import FastAPI, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse
from starlette.background import BackgroundTask

APP_VERSION = "1.2.0"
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


TOR_PROXY = os.environ.get("TOR_PROXY", "socks5h://127.0.0.1:9050")
TOR_ON = os.environ.get("TOR", "1") != "0"
GEO_WORDS = ("not available in your country", "geo", "region", "your location",
             "not available in your area", "blocked in your", "403")


def is_onion(url: str) -> bool:
    host = (urlparse(url).hostname or "").lower()
    return host.endswith(".onion")


def base_opts(via_tor: bool = False):
    o = {
        "quiet": True,
        "no_warnings": True,
        "noplaylist": True,
        "socket_timeout": 30,
        "retries": 3,
        "geo_bypass": True,
        "http_headers": {"User-Agent": "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/124 Mobile Safari/537.36"},
    }
    cf = cookie_file()
    if cf:
        o["cookiefile"] = cf
    proxy = os.environ.get("PROXY", "").strip()
    if via_tor and TOR_ON:
        o["proxy"] = TOR_PROXY
        o["socket_timeout"] = 90
    elif proxy:
        o["proxy"] = proxy
    return o


def run_ydl(url: str, extra: dict, download: bool):
    """Pehle seedha; geo-block ho to Tor se dobara. .onion seedha Tor se."""
    first_tor = is_onion(url)
    tries = [first_tor] if first_tor else [False, True]
    last = None
    for tor in tries:
        if tor and not TOR_ON:
            break
        opts = base_opts(via_tor=tor)
        opts.update(extra)
        try:
            with yt_dlp.YoutubeDL(opts) as ydl:
                return ydl.extract_info(url, download=download)
        except Exception as e:  # noqa
            last = e
            if not tor and not any(w in str(e).lower() for w in GEO_WORDS):
                break
    raise last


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
    # YouTube ki rok: yt-dlp ke is message mein bhi "cookies" likha hota hai, magar video private nahi hoti
    if "not a bot" in low:
        return "YouTube ne hamare server ko thori der ke liye rok diya hai. Video private nahi hai. NexGrab Android ya PC app se try karein."
    if "login" in low or "private" in low or "cookies" in low:
        return "Ye site is video ke liye login maangti hai, ya video private hai. Website bina login ke chalti hai. NexGrab Android ya PC app se try karein."
    if "onion" in low or "socks" in low:
        return "Tor network se rabta nahi hua, thori der baad try karein."
    if "unsupported url" in low:
        return "Yeh link support nahi hota."
    if "429" in low or "rate" in low:
        return "Site ne zyada requests ki wajah se roka hai, thori der baad try karein."
    return msg[:300]


@app.get("/")
def root():
    return {"name": "NexGrab API", "by": "WSNex", "version": APP_VERSION, "status": "online", "tor": TOR_ON}


@app.get("/api/info")
def info(url: str = Query(..., min_length=8)):
    try:
        d = run_ydl(url, {}, download=False)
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


def _codecs(path: str):
    try:
        out = subprocess.run(
            ["ffprobe", "-v", "error", "-show_entries", "stream=codec_type,codec_name", "-of", "json", path],
            capture_output=True, text=True, timeout=60,
        ).stdout
        streams = json.loads(out).get("streams", [])
        v = next((x["codec_name"] for x in streams if x.get("codec_type") == "video"), None)
        a = next((x["codec_name"] for x in streams if x.get("codec_type") == "audio"), None)
        return v, a
    except Exception:  # noqa
        return None, None


def ensure_compatible(path: str) -> str:
    """VP9/AV1/Opus wali file ko H.264 + AAC MP4 mein badalta hai, taake har jagah chale."""
    if os.environ.get("COMPAT", "1") == "0":
        return path
    v, a = _codecs(path)
    if v is None and a is None:
        return path
    v_ok = v in (None, "h264")
    a_ok = a in (None, "aac", "mp3")
    if v_ok and a_ok and path.lower().endswith(".mp4"):
        return path
    out = os.path.splitext(path)[0] + ".nx.mp4"
    cmd = ["ffmpeg", "-y", "-v", "error", "-i", path]
    cmd += ["-c:v", "copy"] if v_ok else ["-c:v", "libx264", "-preset", "veryfast", "-crf", "23", "-pix_fmt", "yuv420p"]
    cmd += ["-c:a", "copy"] if a_ok else ["-c:a", "aac", "-b:a", "160k"]
    cmd += ["-movflags", "+faststart", out]
    try:
        subprocess.run(cmd, check=True, timeout=1800)
        os.remove(path)
        final = os.path.splitext(path)[0] + ".mp4"
        os.replace(out, final)
        return final
    except Exception:  # noqa
        return path


def safe_name(s: str) -> str:
    s = re.sub(r'[\\/:*?"<>|\r\n\t]+', " ", s or "").strip()
    s = re.sub(r"\s+", " ", s)
    return (s[:90] or f"NexGrab_{int(time.time())}")


@app.get("/api/download")
def download(url: str = Query(..., min_length=8), q: str = "best"):
    tmp = tempfile.mkdtemp(prefix="nx_")
    opts = {}
    opts["outtmpl"] = os.path.join(tmp, "%(title).80s.%(ext)s")
    if q == "audio":
        opts["format"] = "bestaudio/best"
        opts["postprocessors"] = [{"key": "FFmpegExtractAudio", "preferredcodec": "mp3", "preferredquality": "192"}]
    else:
        cap = "" if q in ("best", "") else f"[height<={int(q)}]" if q.isdigit() else ""
        # Codec: H.264 video + AAC audio (har phone, WhatsApp, TV par chalta hai)
        opts["format"] = (
            f"bestvideo{cap}[vcodec^=avc1]+bestaudio[acodec^=mp4a]/"
            f"bestvideo{cap}[ext=mp4]+bestaudio[ext=m4a]/bestvideo{cap}+bestaudio/best{cap}/best"
        )
        opts["format_sort"] = ["vcodec:h264", "res", "acodec:aac"]
        opts["merge_output_format"] = "mp4"
    try:
        d = run_ydl(url, opts, download=True)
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
    if q != "audio":
        path = ensure_compatible(path)
    ext = os.path.splitext(path)[1] or (".mp3" if q == "audio" else ".mp4")
    name = safe_name(title) + ext
    ascii_name = name.encode("ascii", "ignore").decode() or f"NexGrab{ext}"
    headers = {
        "Content-Disposition": f"attachment; filename=\"{ascii_name}\"; filename*=UTF-8''{quote(name)}"
    }
    return FileResponse(
        path,
        # Sahi qisam (video/mp4 waghera) - taake phone ki gallery / WhatsApp mein nazar aaye
        media_type=(mimetypes.guess_type(name)[0] or "application/octet-stream"),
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

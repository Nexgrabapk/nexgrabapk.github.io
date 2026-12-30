"""docs/ (GitHub Pages) ke saare pages yahan se bante hain: python tools/build_site.py

Design: ek hi box (koi bhi link - platform khud pehchanta hai), light + dark theme, tight spacing.
Platform ke alag pages ab sirf home par bhejte hain (purane links toot na jayein).
"""
import json, os, datetime, html

BASE = "https://nexgrabapk.github.io/"
OUT = os.path.join(os.path.dirname(__file__), "..", "docs")
REL = "https://github.com/Nexgrabapk/nexgrabapk.github.io/releases/latest"
DL = REL + "/download/"
TODAY = datetime.date.today().isoformat()
# App ka version (pubspec se) - Google ko batane ke liye
try:
    VER = next(l.split(':', 1)[1].strip().split('+')[0] for l in open(os.path.join(os.path.dirname(__file__), '..', 'app', 'pubspec.yaml')) if l.startswith('version:'))
except Exception:
    VER = ''

SHOTS = {
  'android-grab': ('NexGrab Android app: link paste kar ke quality ya MP3 chunein', 'Android: link paste, quality chunein', 390, 812),
  'android-downloads': ('NexGrab Android app: ek saath kai downloads, raftaar aur Pause / Resume', 'Android: kai downloads ek saath', 390, 812),
  'pc-main': ('NexGrab Windows PC app: IDM jaisa download manager, Tor switch aur browser extension', 'Windows: IDM jaisa download manager', 1100, 690),
  'pc-dialog': ('NexGrab Windows: download se pehle file ka naam, folder aur quality chunein', 'Windows: naam aur folder pehle chunein', 1100, 690),
}

def fig(k, cls):
    alt, cap, w, h = SHOTS[k]
    return (f'<figure class="{cls}"><img src="assets/shots/{k}.webp" width="{w}" height="{h}" alt="{alt}" loading="lazy" decoding="async">'
            f'<figcaption>{cap}</figcaption></figure>')

GALLERY_HOME = ('<h2>App ki jhalak</h2><div class="shots">' + fig('android-grab', 'ph') + fig('android-downloads', 'ph')
                + fig('pc-main', 'pcw') + '</div>')
GALLERY_APPS = ('<h2>App ki jhalak</h2><div class="shots">' + fig('android-grab', 'ph') + fig('android-downloads', 'ph')
                + fig('pc-main', 'pcw') + '</div><div class="shots two">' + fig('pc-dialog', 'pcw') + '</div>')

def app_ld():
    shots = [BASE + 'assets/shots/' + k + '.webp' for k in SHOTS]
    common = {"@context": "https://schema.org", "@type": "SoftwareApplication", "applicationCategory": "MultimediaApplication",
              "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"}, "publisher": {"@type": "Organization", "name": "WSNex"}}
    a = dict(common, name="NexGrab for Android", operatingSystem="Android 7.0+", downloadUrl=DL + "NexGrab-Android.apk",
             screenshot=shots[:2], fileSize="150MB")
    w = dict(common, name="NexGrab for Windows", operatingSystem="Windows 10, Windows 11", downloadUrl=DL + "NexGrab-Windows-Setup.exe",
             screenshot=shots[2:])
    if VER:
        a["softwareVersion"] = VER
        w["softwareVersion"] = VER
    return [a, w]

NAV = [("index.html", "Home"), ("downloads.html", "Apps"), ("extension-guide.html", "Extension"), ("faq.html", "FAQ")]

# Dark/light: page paint hone se pehle (flash na ho)
THEME_BOOT = """<script>(function(){try{var t=localStorage.getItem('nx-theme');if(!t)t=matchMedia('(prefers-color-scheme: light)').matches?'light':'dark';document.documentElement.dataset.theme=t}catch(e){document.documentElement.dataset.theme='dark'}})()</script>"""

TOOL = """<div class="tool" id="tool">
  <div class="field">
    <span class="plat" id="plat" aria-hidden="true">🔗</span>
    <input id="url" type="url" inputmode="url" autocomplete="off" placeholder="Koi bhi video ya file ka link paste karein" aria-label="Video link">
    <button class="btn ghost" id="paste" type="button">Paste</button>
    <button class="btn" id="go" type="button">Download</button>
  </div>
  <div class="hint" id="hint">YouTube, Instagram, TikTok, Facebook, X, Pinterest, Vimeo aur 1000+ sites. Link khud pehchana jata hai.</div>
  <div id="msg" class="msg" role="status"></div>
  <div id="result" class="result" hidden>
    <img id="thumb" alt="" loading="lazy">
    <div class="rbody"><h3 id="title"></h3><div id="meta" class="meta"></div><div id="q" class="q"></div></div>
  </div>
</div>"""

APPS = f"""<div class="apps">
<a class="app" href="{DL}NexGrab-Android.apk"><span class="ai">📱</span><span><b>Android app</b><small>Phone par 1000+ sites, Tor, ek saath kai downloads</small></span></a>
<a class="app" href="https://github.com/Nexgrabapk/nexgrabapk.github.io/releases/latest/download/NexGrab-Windows-Setup.exe"><span class="ai">💻</span><span><b>Windows PC</b><small>IDM jaisa: naam, folder, Pause / Resume</small></span></a>
<a class="app" href="extension-guide.html"><span class="ai">🧩</span><span><b>Chrome / Edge</b><small>Video par seedha Download button</small></span></a>
</div>"""

PAGES = [
 dict(file="index.html", h1="Koi bhi video, <em>ek link</em> se",
  title="NexGrab - Free Video Downloader and IDM Alternative for Android and PC",
  desc="Paste any video link and download it in HD or as MP3. Free IDM-style download manager for Android and Windows: YouTube, Instagram, TikTok, Facebook, X and 1000+ sites. No login.",
  sub="Link paste karein, quality chunein, download. Na sign-up, na alag alag page.",
  tool=True, body=f"""
<div class="feats">
<div><b>⚡ HD aur MP3</b><span>1080p tak video, 192 kbps audio</span></div>
<div><b>🌍 VPN wali videos</b><span>Doosre mulk ki video bhi, VPN ke baghair</span></div>
<div><b>🧅 Tor / .onion</b><span>Tor Browser ke baghair .onion links</span></div>
</div>
<h2>Teen qadam</h2>
<ol class="how"><li><b>Copy</b><span>App ya site mein Share → Copy link</span></li><li><b>Paste</b><span>Upar box mein paste karein</span></li><li><b>Download</b><span>Quality ya MP3 chun kar save</span></li></ol>
{GALLERY_HOME}
<h2>Apps bhi hain</h2>
{APPS}
""", faq=[("Kya NexGrab free hai?", "Haan, bilkul free. Koi account ya login nahi chahiye."),
          ("Instagram / Facebook ke liye alag page?", "Nahi. Har link isi ek box mein paste karein, NexGrab khud pehchanta hai ke link kis site ka hai."),
          ("VPN wali video kaise?", "VPN band kar ke wohi link paste karein. NexGrab doosre raaste se video laane ki koshish karta hai."),
          ("Mobile par chalta hai?", "Haan, kisi bhi browser mein. Android ke liye app bhi hai.")]),
 dict(file="downloads.html", h1="NexGrab <em>apps</em>",
  title="Download NexGrab - Android APK, Windows PC App and Browser Extension",
  desc="Get NexGrab free: Android APK, Windows PC app with an IDM-style download manager (free IDM alternative), and the Chrome / Edge extension.",
  sub="Phone, PC aur browser, teeno free.", tool=False, body=f"""
{APPS}
<h2>Android</h2>
<ol><li>APK download kar ke kholein, "Install unknown apps" ki ijazat dein.</li><li>Install. Naya version aaye to app khud <b>Update</b> dikhati hai.</li></ol>
<h2>Windows</h2>
<ol><li>Setup chalayein. Windows "Unknown publisher" dikhaye to <b>More info → Run anyway</b>.</li><li>Next → Install. App tray mein chalti hai aur Chrome ke downloads pakad leti hai.</li></ol>
{GALLERY_APPS}
<p class="small">Sab files GitHub Releases se aati hain · <a href="{REL}">purane versions</a></p>
""", faq=[("Install nahi ho rahi?", "Phone mein purani NexGrab ho to pehle uninstall kar ke nayi install karein."),
          ("Windows 'Unknown publisher' kyun?", "App abhi paid code-signing certificate ke baghair hai. More info → Run anyway.")]),
 dict(file="extension-guide.html", h1="Extension <em>lagayein</em>",
  title="Install the NexGrab Extension in Chrome and Edge",
  desc="Add the NexGrab download extension to Chrome or Microsoft Edge in four steps, from the Windows app or the zip file.",
  sub="Chrome ya Edge mein 4 qadam.", tool=False, body=f"""
<div class="steps">
<div class="st"><b>1</b><p>NexGrab PC app mein left side <b>Browser Extension</b> dabayein. Folder <code>Downloads\\NexGrab-Extension</code> ban kar khul jayega.<br><span class="small">Ya <a href="{DL}NexGrab-Extension.zip">zip file</a> download kar ke Extract karein.</span></p></div>
<div class="st"><b>2</b><p>Address bar mein <code>chrome://extensions</code> likhein (Edge: <code>edge://extensions</code>).</p></div>
<div class="st"><b>3</b><p>Upar <b>Developer mode</b> on karein, phir <b>Load unpacked</b> dabayein.</p></div>
<div class="st"><b>4</b><p><b>NexGrab-Extension</b> folder chunein. Ab video par <b>⬇ Download</b> button aata hai aur Chrome ke downloads NexGrab mein jate hain.</p></div>
</div>
<p class="small">Extension ka folder delete na karein. Naya version lagane ke baad khule pages ek dafa refresh (F5) kar lein.</p>
""", faq=[("Developer mode safe hai?", "Haan, is se sirf aap ki chuni hui extension load hoti hai.")]),
 dict(file="faq.html", h1="Aksar <em>sawal</em>",
  title="NexGrab FAQ - Help with Downloads, Formats and Safety",
  desc="Answers about NexGrab: supported sites, quality, MP3, VPN and Tor links, apps, safety and privacy.",
  sub="", tool=False, body="", faq=[
   ("Kya NexGrab safe hai?", "Haan. Website par koi ads ya extra software nahi. File seedha aap ke device par save hoti hai."),
   ("Video kahan save hoti hai?", "Browser ke Downloads folder mein. Android app mein Download/NexGrab, PC app mein jo folder aap chunein."),
   ("Download shuru nahi ho raha?", "Server pehle file tayyar karta hai, lambi video mein 1-2 minute lag sakte hain. Server so raha ho to pehli dafa thora zyada."),
   ("Private videos?", "Website par private / login wali videos nahi. Android app mein apna account connect kar ke ho sakti hain."),
   ("Copyright?", "Sirf apni ya ijazat wali videos download karein. Doosron ka content dobara upload ya bechna mana hai.")]),
]

IDM = dict(file="idm-alternative.html", h1="Free <em>IDM alternative</em>",
  title="Free IDM Alternative for Android and Windows - NexGrab Download Manager",
  desc="Looking for IDM for Android or a free Internet Download Manager alternative? NexGrab catches downloads from Chrome and Edge, lets you rename, pick a folder, pause and resume - free on Windows and Android.",
  sub="IDM jaisa download manager, PC aur Android dono par, bilkul free.", tool=False, body=f"""
<p><b>IDM (Internet Download Manager)</b> sirf Windows par chalta hai aur paid hai. NexGrab wohi aasani free deta hai, aur Android par bhi.
NexGrab is a free download manager that works like IDM: it catches downloads from your browser, asks where to save them and keeps them resumable.</p>
<h2>IDM jaisi cheezein</h2>
<div class="feats f2">
<div><b>📥 Browser se pakad</b><span>Chrome / Edge ke downloads khud NexGrab mein</span></div>
<div><b>✏️ Naam aur folder</b><span>Download se pehle poochta hai, IDM ki tarah</span></div>
<div><b>⏯ Pause / Resume</b><span>Net toote to wahin se aage</span></div>
<div><b>⬇ Video par button</b><span>Extension se har video par Download</span></div>
<div><b>📦 Har file</b><span>Video, MP3, zip, apk, pdf, sab</span></div>
<div><b>📱 Android bhi</b><span>Phone par bhi wohi download manager</span></div>
</div>
<h2>NexGrab vs IDM</h2>
<table class="cmp"><thead><tr><th></th><th>NexGrab</th><th>IDM</th></tr></thead><tbody>
<tr><td>Qeemat / Price</td><td>Free</td><td>Paid (trial ke baad)</td></tr>
<tr><td>Windows</td><td>✔</td><td>✔</td></tr>
<tr><td>Android</td><td>✔</td><td>✘</td></tr>
<tr><td>Chrome / Edge extension</td><td>✔</td><td>✔</td></tr>
<tr><td>Pause / Resume</td><td>✔</td><td>✔</td></tr>
<tr><td>YouTube, Instagram, TikTok, 1000+ sites</td><td>✔</td><td>Kuch sites</td></tr>
<tr><td>Tor / .onion links</td><td>✔</td><td>✘</td></tr>
</tbody></table>
<h2>Download karein</h2>
{APPS}
{GALLERY_APPS}
<p class="small">IDM / Internet Download Manager Tonec Inc. ka trademark hai. NexGrab (WSNex) ka IDM se koi taluq nahi; yahan sirf muqabla dikhaya gaya hai.</p>
""", faq=[("Is NexGrab a free alternative to IDM?", "Haan. NexGrab Windows aur Android dono par free hai, koi trial ya serial key nahi."),
          ("IDM for Android hai?", "IDM ka Android app nahi. NexGrab ka Android app phone par wohi kaam karta hai: link paste, quality chunein, background mein download."),
          ("Chrome ke downloads NexGrab mein kaise?", "PC app install kar ke extension lagayein (Extension page). Phir Chrome ka har download NexGrab poochta hai, IDM ki tarah."),
          ("Download toot jaye to?", "Pause / Resume se wahin se aage chalta hai, shuru se nahi.")])

PRIVACY = dict(file="privacy.html", h1="Privacy aur <em>shartein</em>", title="NexGrab Privacy Policy and Terms",
  desc="NexGrab privacy policy and terms of use.", sub="", tool=False, faq=[], body="""
<h2>Privacy</h2><p>NexGrab koi account nahi banata, aur aap ke links ya downloads ka record nahi rakhta. File seedha aap ke device par jati hai.</p>
<h2>Istemal ki shartein</h2><ul><li>Sirf woh content download karein jis ka aap ko haq ya ijazat ho.</li><li>Doosron ka copyright content dobara upload ya bechna mana hai.</li><li>Ghair-qanooni content ke liye NexGrab ka istemal mana hai.</li></ul>
<p>Copyright shikayat: GitHub issues par report karein.</p>""")

# Purane platform pages: home par bhejo (search / purane links ke liye)
OLD = ["youtube-video-downloader.html", "instagram-reels-downloader.html", "tiktok-video-downloader.html",
       "facebook-video-downloader.html", "twitter-video-downloader.html", "vpn-tor-video-downloader.html"]


def page(p):
    url = BASE + ("" if p["file"] == "index.html" else p["file"])
    navh = "".join(f'<a href="{f}"{" aria-current=page" if f == p["file"] else ""}>{n}</a>' for f, n in NAV)
    faqh = "".join(f"<details><summary>{html.escape(q)}</summary><p>{html.escape(a)}</p></details>" for q, a in p["faq"])
    ld = [{"@context": "https://schema.org", "@type": "WebApplication", "name": "NexGrab", "url": url,
           "applicationCategory": "MultimediaApplication", "operatingSystem": "Any",
           "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"},
           "description": p["desc"], "publisher": {"@type": "Organization", "name": "WSNex"}}]
    if p["file"] in ("index.html", "downloads.html"):
        ld += app_ld()
    if p["faq"]:
        ld.append({"@context": "https://schema.org", "@type": "FAQPage", "mainEntity": [
            {"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": a}} for q, a in p["faq"]]})
    sub = f'<p class="sub">{p["sub"]}</p>' if p["sub"] else ""
    faq_block = ""
    if faqh:
        faq_block = faqh if p["file"] == "faq.html" else f"<h2>Sawal</h2>{faqh}"
    return f"""<!DOCTYPE html>
<html lang="ur-Latn" data-theme="dark">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{p['title']}</title>
<meta name="description" content="{p['desc']}">
<meta name="robots" content="index,follow,max-image-preview:large">
<link rel="canonical" href="{url}">
<meta name="theme-color" content="#0f1115" media="(prefers-color-scheme: dark)">
<meta name="theme-color" content="#f6f7f9" media="(prefers-color-scheme: light)">
<link rel="icon" type="image/png" href="favicon.png">
<link rel="apple-touch-icon" href="assets/logo-192.png">
<link rel="manifest" href="manifest.webmanifest">
<meta property="og:type" content="website"><meta property="og:site_name" content="NexGrab">
<meta property="og:title" content="{p['title']}"><meta property="og:description" content="{p['desc']}">
<meta property="og:url" content="{url}"><meta property="og:image" content="{BASE}assets/og.png">
<meta property="og:image:width" content="1200"><meta property="og:image:height" content="630">
<meta property="og:image:alt" content="NexGrab Android aur Windows app">
<meta property="og:locale" content="en_US"><meta name="twitter:image" content="{BASE}assets/og.png">
<meta name="twitter:card" content="summary_large_image">
{THEME_BOOT}
<link rel="stylesheet" href="assets/style.css">
<script type="application/ld+json">{json.dumps(ld, ensure_ascii=False)}</script>
</head>
<body>
<header><div class="wrap bar"><a class="brand" href="index.html"><img src="assets/logo-192.png" alt="" width="28" height="28"><span>NexGrab</span></a>
<nav>{navh}</nav>
<button class="theme" id="theme" type="button" aria-label="Light / dark theme" title="Light / dark"><span class="sun">☀️</span><span class="moon">🌙</span></button></div></header>
<main class="wrap">
<section class="hero"><h1>{p['h1']}</h1>{sub}</section>
{TOOL if p.get('tool') else ''}
{p['body']}
{faq_block}
</main>
<footer><div class="wrap">NexGrab · WSNex · <a href="downloads.html">Apps</a> · <a href="idm-alternative.html">IDM alternative</a> · <a href="extension-guide.html">Extension</a> · <a href="faq.html">FAQ</a> · <a href="privacy.html">Privacy</a><br><span>NexGrab koi video store nahi karta. Sirf apne haq wala content download karein.</span></div></footer>
<script src="assets/app.js" defer></script>
</body>
</html>
"""


def redirect(f):
    return (f'<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>NexGrab</title>'
            f'<link rel="canonical" href="{BASE}"><meta name="robots" content="noindex,follow">'
            f'<meta http-equiv="refresh" content="0;url=./"></head><body><a href="./">NexGrab</a></body></html>')


all_pages = PAGES + [IDM, PRIVACY]
for p in all_pages:
    with open(os.path.join(OUT, p["file"]), "w", encoding="utf-8") as f:
        f.write(page(p))
for f in OLD + ["download-app.html"]:
    with open(os.path.join(OUT, f), "w", encoding="utf-8") as fh:
        fh.write(redirect(f) if f != "download-app.html" else redirect(f).replace(f'url=./', 'url=downloads.html').replace(f'href="{BASE}"', f'href="{BASE}downloads.html"'))
with open(os.path.join(OUT, "sitemap.xml"), "w") as f:
    f.write('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" '
            'xmlns:image="http://www.google.com/schemas/sitemap-image/1.1">\n')
    for p in all_pages:
        u = BASE + ("" if p["file"] == "index.html" else p["file"])
        pr = "1.0" if p["file"] == "index.html" else ("0.3" if p["file"] == "privacy.html" else "0.7")
        imgs = ""
        if p["file"] in ("index.html", "downloads.html"):
            imgs = "".join(f"<image:image><image:loc>{BASE}assets/shots/{k}.webp</image:loc></image:image>" for k in SHOTS)
        f.write(f"  <url><loc>{u}</loc><lastmod>{TODAY}</lastmod><priority>{pr}</priority>{imgs}</url>\n")
    f.write("</urlset>\n")
open(os.path.join(OUT, "robots.txt"), "w").write(f"User-agent: *\nAllow: /\n\nSitemap: {BASE}sitemap.xml\n")
json.dump({"name": "NexGrab - Video Downloader", "short_name": "NexGrab", "start_url": "./", "display": "standalone",
           "background_color": "#0f1115", "theme_color": "#0f1115",
           "icons": [{"src": "assets/logo-192.png", "sizes": "192x192", "type": "image/png"},
                     {"src": "assets/logo-512.png", "sizes": "512x512", "type": "image/png"}]},
          open(os.path.join(OUT, "manifest.webmanifest"), "w"), indent=1)
open(os.path.join(OUT, ".nojekyll"), "w").write("")
open(os.path.join(OUT, "404.html"), "w").write(redirect("404"))
print("pages:", len(all_pages), "redirects:", len(OLD) + 1)

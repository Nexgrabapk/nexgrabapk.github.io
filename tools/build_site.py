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
  'pc-window': ('NexGrab Windows: har download ki alag window, speed limit aur speed balancer', 'Windows: speed limit aur balancer ke saath alag window', 623, 383),
  'pc-dialog': ('NexGrab Windows: download se pehle file ka naam, folder aur quality chunein', 'Windows: naam aur folder pehle chunein', 1100, 690),
}

ICONS = {
  'link': '<path d="M10 14a4 4 0 0 0 6 .4l3-3a4.2 4.2 0 0 0-6-6l-1.200 1.200"/><path d="M14 10a4 4 0 0 0-6-.4l-3 3a4.200 4.200 0 0 0 6 6l1.200-1.200"/>',
  'check': '<path d="m5 12.500 4.500 4.500L19 7.500"/>',
  'down': '<path d="M12 4v11m-5-4.500 5 5 5-5M5 20h14"/>',
  'next': '<path d="M5 12h14m-5-5 5 5-5 5"/>',
  'chev': '<path d="m6 9 6 6 6-6"/>',
  'sun': '<circle cx="12" cy="12" r="4"/><path d="M12 2.500v2m0 15v2M2.500 12h2m15 0h2M5.300 5.300l1.400 1.400m10.600 10.600 1.400 1.400m0-13.400-1.400 1.400M6.700 17.300l-1.400 1.400"/>',
  'moon': '<path d="M20 14.500A8.500 8.500 0 0 1 9.500 4a8.500 8.500 0 1 0 10.500 10.500Z"/>',
  'phone': '<rect x="7" y="2.500" width="10" height="19" rx="2.500"/><path d="M11 18.500h2"/>',
  'pc': '<rect x="3" y="4" width="18" height="12" rx="2"/><path d="M9 20h6m-3-4v4"/>',
  'ext': '<path d="M9 5a2 2 0 1 1 4 0v1h4a1 1 0 0 1 1 1v4h1a2 2 0 1 1 0 4h-1v4a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h3Z"/>',
}

def ic(k, cls=""):
    return f'<svg class="i{" " + cls if cls else ""}" viewBox="0 0 24 24" aria-hidden="true">{ICONS[k]}</svg>'

def img(k, lazy=True):
    alt, cap, w, h = SHOTS[k]
    return f'<img src="assets/shots/{k}.webp" width="{w}" height="{h}" alt="{alt}"{" loading=lazy" if lazy else ""} decoding="async">'

def fig(k):
    return f'<figure>{img(k)}<figcaption>{SHOTS[k][1]}</figcaption></figure>'

def sec(body, cls=""):
    return f'<section class="s"><div class="wrap{" " + cls if cls else ""}">{body}</div></section>'

def ul(items, cls="list", tag="ul"):
    return f'<{tag} class="{cls}">' + "".join(f"<li><b>{a}</b><span>{b}</span></li>" for a, b in items) + f"</{tag}>"

def app_ld():
    shots = [BASE + 'assets/shots/' + k + '.webp' for k in ('android-grab', 'android-downloads', 'pc-main', 'pc-dialog')]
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

TOOL = f"""<div class="tool" id="tool">
  <div class="field">
    <span class="plat" id="plat" aria-hidden="true">{ic('link', 'n')}{ic('check', 'y')}</span>
    <input id="url" type="url" inputmode="url" autocomplete="off" placeholder="Koi bhi video ya file ka link" aria-label="Video link">
    <button class="btn ghost" id="paste" type="button">Paste</button>
    <button class="btn" id="go" type="button">Download</button>
  </div>
  <div id="msg" class="msg" role="status"></div>
  <div id="result" class="result" hidden>
    <img id="thumb" alt="" loading="lazy">
    <div class="rbody"><h3 id="title"></h3><div id="meta" class="meta"></div><div id="q" class="q"></div></div>
  </div>
</div>
<div class="hint" id="hint">YouTube, Instagram, TikTok, Facebook, X, Pinterest, Vimeo aur 1000+ sites. Link khud pehchana jata hai.</div>"""

APPS = f"""<div class="get">
<a href="{DL}NexGrab-Android.apk">{ic('phone')}<span><b>Android app</b><small>1000+ sites, playlist, apna player, kai downloads ek saath</small></span>{ic('down')}</a>
<a href="{DL}NexGrab-Windows-Setup.exe">{ic('pc')}<span><b>Windows PC</b><small>IDM jaisa: alag window, speed limit, Pause / Resume</small></span>{ic('down')}</a>
<a href="extension-guide.html">{ic('ext')}<span><b>Chrome / Edge</b><small>Video par seedha Download button</small></span>{ic('next')}</a>
</div>"""

F_ANDROID = [("Player", "Video aur gaane app mein, landscape aur 2x speed"),
             ("ZIP / RAR", "Andar ki video baghair nikale chalayein"),
             ("Share se seedha", "YouTube waghera ke Share menu mein NexGrab")]
F_WINDOWS = [("Alag windows", "Har download ki apni choti window, IDM jaisi"),
             ("Speed limiter", "Har file ki had KB/sec mein, on / off"),
             ("Speed balancer", "Kai files ho to speed sab mein barabar")]
F_BOTH = [("YouTube playlist", "Poori playlist ya mix ek button se list mein"),
          ("Links ki list / Excel", "Kai links ek saath dalein, quality ek dafa chunein"),
          ("Kai downloads ek saath", "Kitni chalein, Settings mein khud chunein")]
PHONES = f'<figure><div class="phones">{img("android-downloads")}{img("android-grab")}</div><figcaption>Android: link paste, quality chunein, kai downloads ek saath</figcaption></figure>'

PAGES = [
 dict(file="index.html", h1="Koi bhi video,<br>ek link se",
  title="NexGrab - Free Video Downloader and IDM Alternative for Android and PC",
  desc="Paste any video link and download it in HD or as MP3. Free IDM-style download manager for Android and Windows: YouTube, Instagram, TikTok, Facebook, X and 1000+ sites. No login.",
  sub="Link paste karein, quality chunein, download. Na sign-up, na alag alag page.",
  tool=True, body="\n".join([
   sec(ul([("HD aur MP3", "1080p tak video, 192 kbps audio"), ("VPN wali videos", "Doosre mulk ki video bhi, VPN ke baghair"),
           ("Tor / .onion", "Tor Browser ke baghair .onion links")], "cols")),
   sec("<h2>Teen qadam</h2>" + ul([("Copy", "App ya site mein Share, phir Copy link"), ("Paste", "Upar box mein paste karein"),
           ("Download", "Quality ya MP3 chun kar save")], "cols how", "ol")),
   sec(f'{fig("pc-main")}<div><h2>Windows par IDM jaisa</h2>{ul(F_WINDOWS)}<a class="btn" href="{DL}NexGrab-Windows-Setup.exe">{ic("down")}Windows ke liye</a></div>', "duo"),
   sec(f'<div><h2>Phone par apna player bhi</h2>{ul(F_ANDROID)}<a class="btn" href="{DL}NexGrab-Android.apk">{ic("down")}Android ke liye</a></div>{PHONES}', "duo flip"),
   sec(f'<div><h2>Poori list ek saath</h2>{ul(F_BOTH)}</div><div><h2>Video par Download button</h2><p class="lede">Chrome aur Edge ki extension har video par button lagati hai. Lagane mein 4 qadam.</p><a class="btn ghost" href="extension-guide.html">{ic("ext")}Extension lagayein</a></div>', "both"),
  ]), faq=[("Kya NexGrab free hai?", "Haan, bilkul free. Koi account ya login nahi chahiye."),
          ("Instagram / Facebook ke liye alag page?", "Nahi. Har link isi ek box mein paste karein, NexGrab khud pehchanta hai ke link kis site ka hai."),
          ("VPN wali video kaise?", "VPN band kar ke wohi link paste karein. NexGrab doosre raaste se video laane ki koshish karta hai."),
          ("Poori YouTube playlist download hoti hai?", 'Haan, app mein. Playlist ka link paste karein ya extension mein "Poori playlist" dabayein, phir jo videos nahi chahiye hata dein.'),
          ("Mobile par chalta hai?", "Haan, kisi bhi browser mein. Android ke liye app bhi hai.")]),
 dict(file="downloads.html", h1="NexGrab apps",
  title="Download NexGrab - Android APK, Windows PC App and Browser Extension",
  desc="Get NexGrab free: Android APK, Windows PC app with an IDM-style download manager (free IDM alternative), and the Chrome / Edge extension.",
  sub="Phone, PC aur browser, teeno free.", tool=False, body="\n".join([
   sec(APPS),
   sec(f"""<div><h2>Android par install</h2><ol class="num"><li>APK download kar ke kholein, "Install unknown apps" ki ijazat dein.</li><li>Install. Naya version aaye to app khud <b>Update</b> dikhati hai.</li></ol></div>
<div><h2>Windows par install</h2><ol class="num"><li>Setup chalayein. Windows "Unknown publisher" dikhaye to <b>More info</b>, phir <b>Run anyway</b>.</li><li>Next, phir Install. App tray mein chalti hai aur Chrome ke downloads pakad leti hai.</li></ol></div>""", "both"),
   sec(f'{fig("pc-main")}<div><h2>Windows par IDM jaisa</h2>{ul(F_WINDOWS)}</div>', "duo"),
   sec(fig("pc-window") + fig("pc-dialog"), "pair"),
   sec(f'<div><h2>Phone par apna player bhi</h2>{ul(F_ANDROID)}</div>{PHONES}', "duo flip"),
   sec(f'<h2>Dono par</h2><div style="margin-top:12px">{ul(F_BOTH, "cols")}</div><p class="small" style="margin-top:20px">Sab files GitHub Releases se aati hain. <a href="{REL}">Purane versions</a></p>'),
  ]), faq=[("Install nahi ho rahi?", "Phone mein purani NexGrab ho to pehle uninstall kar ke nayi install karein."),
          ("Windows 'Unknown publisher' kyun?", "App abhi paid code-signing certificate ke baghair hai. More info → Run anyway.")]),
 dict(file="extension-guide.html", h1="Extension lagayein",
  title="Install the NexGrab Extension in Chrome and Edge",
  desc="Add the NexGrab download extension to Chrome or Microsoft Edge in four steps, from the Windows app or the zip file.",
  sub="Chrome ya Edge mein 4 qadam.", tool=False, body=sec(f"""<ol class="steps">
<li><div><p>NexGrab PC app mein left side <b>Browser Extension</b> dabayein. Folder <code>Downloads\\NexGrab-Extension</code> ban kar khul jayega.</p><p class="small">Ya <a href="{DL}NexGrab-Extension.zip">zip file</a> download kar ke Extract karein.</p></div></li>
<li><p>Address bar mein <code>chrome://extensions</code> likhein (Edge: <code>edge://extensions</code>).</p></li>
<li><p>Upar <b>Developer mode</b> on karein, phir <b>Load unpacked</b> dabayein.</p></li>
<li><p><b>NexGrab-Extension</b> folder chunein. Ab video par <b>Download</b> button aata hai aur Chrome ke downloads NexGrab mein jate hain.</p></li>
</ol>
<p class="small">Extension ka folder delete na karein. Naya version lagane ke baad khule pages ek dafa refresh (F5) kar lein.</p>"""),
  faq=[("Developer mode safe hai?", "Haan, is se sirf aap ki chuni hui extension load hoti hai.")]),
 dict(file="faq.html", h1="Aksar sawal",
  title="NexGrab FAQ - Help with Downloads, Formats and Safety",
  desc="Answers about NexGrab: supported sites, quality, MP3, VPN and Tor links, apps, safety and privacy.",
  sub="", tool=False, body="", faq=[
   ("Kya NexGrab safe hai?", "Haan. Website par koi ads ya extra software nahi. File seedha aap ke device par save hoti hai."),
   ("Video kahan save hoti hai?", "Browser ke Downloads folder mein. Android app mein Download/NexGrab, PC app mein jo folder aap chunein."),
   ("Download shuru nahi ho raha?", "Server pehle file tayyar karta hai, lambi video mein 1-2 minute lag sakte hain. Server so raha ho to pehli dafa thora zyada."),
   ('"YouTube ne rok diya" / "not a bot" kyun aata hai?', "YouTube kabhi kabhi poore internet connection (IP) ko thori der ke liye rok deta hai. Mobile data ya hotspot se try karein, ya kuch der baad dobara. Baar baar na dabayein."),
   ("ZIP, PDF ya APK kaise khulegi?", "Download ke baad Open dabayein, file apni default app mein khulti hai. Android par APK ke saath Install ka button aata hai."),
   ("Private videos?", "Website par private / login wali videos nahi. Android app mein apna account connect kar ke ho sakti hain."),
   ("Copyright?", "Sirf apni ya ijazat wali videos download karein. Doosron ka content dobara upload ya bechna mana hai.")]),
]

IDM = dict(file="idm-alternative.html", h1="Free IDM alternative",
  title="Free IDM Alternative for Android and Windows - NexGrab Download Manager",
  desc="Looking for IDM for Android or a free Internet Download Manager alternative? NexGrab catches downloads from Chrome and Edge, lets you rename, pick a folder, pause and resume - free on Windows and Android.",
  sub="IDM jaisa download manager, PC aur Android dono par, bilkul free.", tool=False, body=sec("""<div class="text"><p><b>IDM (Internet Download Manager)</b> sirf Windows par chalta hai aur paid hai. NexGrab wohi aasani free deta hai, aur Android par bhi.</p>
<p>NexGrab is a free download manager that works like IDM: it catches downloads from your browser, asks where to save them and keeps them resumable.</p></div>""")
 + sec("""<h2>NexGrab aur IDM ka muqabla</h2>
<div class="tbl"><table class="cmp"><thead><tr><th></th><th>NexGrab</th><th>IDM</th></tr></thead><tbody>
<tr><td>Qeemat / Price</td><td>Free</td><td>Paid (trial ke baad)</td></tr>
<tr><td>Windows</td><td>Haan</td><td>Haan</td></tr>
<tr><td>Android</td><td>Haan</td><td class="no">Nahi</td></tr>
<tr><td>Chrome / Edge extension</td><td>Haan</td><td>Haan</td></tr>
<tr><td>Pause / Resume</td><td>Haan</td><td>Haan</td></tr>
<tr><td>Speed limiter</td><td>Haan</td><td>Haan</td></tr>
<tr><td>YouTube, Instagram, TikTok, 1000+ sites</td><td>Haan</td><td>Kuch sites</td></tr>
<tr><td>Tor / .onion links</td><td>Haan</td><td class="no">Nahi</td></tr>
</tbody></table></div>""")
 + sec("<div>" + fig("pc-main") + "</div><div><h2>IDM jaisi cheezein</h2>" + ul([
   ("Browser se pakad", "Chrome / Edge ke downloads khud NexGrab mein"), ("Naam aur folder", "Download se pehle poochta hai, IDM ki tarah"),
   ("Pause / Resume", "Net toote to wahin se aage"), ("Video par button", "Extension se har video par Download")]) + "</div>", "duo")
 + sec(ul([("Har file", "Video, MP3, zip, apk, pdf, sab"), ("Speed limiter", "Har file ki had KB/sec mein"),
   ("Speed balancer", "Kai files mein speed barabar")], "cols"))
 + sec(fig("pc-window") + fig("pc-dialog"), "pair")
 + sec('<div><h2>Android bhi</h2><p class="lede">Phone par bhi wohi download manager.</p></div>' + PHONES, "duo flip")
 + sec("<h2>Download karein</h2><div style='margin-top:14px'>" + APPS + "</div>" + """<p class="small" style="margin-top:16px">IDM / Internet Download Manager Tonec Inc. ka trademark hai. NexGrab (WSNex) ka IDM se koi taluq nahi; yahan sirf muqabla dikhaya gaya hai.</p>"""), faq=[("Is NexGrab a free alternative to IDM?", "Haan. NexGrab Windows aur Android dono par free hai, koi trial ya serial key nahi."),
          ("IDM for Android hai?", "IDM ka Android app nahi. NexGrab ka Android app phone par wohi kaam karta hai: link paste, quality chunein, background mein download."),
          ("Chrome ke downloads NexGrab mein kaise?", "PC app install kar ke extension lagayein (Extension page). Phir Chrome ka har download NexGrab poochta hai, IDM ki tarah."),
          ("Download toot jaye to?", "Pause / Resume se wahin se aage chalta hai, shuru se nahi.")])

PRIVACY = dict(file="privacy.html", h1="Privacy aur shartein", title="NexGrab Privacy Policy and Terms",
  desc="NexGrab privacy policy and terms of use.", sub="", tool=False, faq=[], body=sec("""<h2>Privacy</h2><p>NexGrab koi account nahi banata, aur aap ke links ya downloads ka record nahi rakhta. File seedha aap ke device par jati hai.</p>
<h2>Istemal ki shartein</h2><ul><li>Sirf woh content download karein jis ka aap ko haq ya ijazat ho.</li><li>Doosron ka copyright content dobara upload ya bechna mana hai.</li><li>Ghair-qanooni content ke liye NexGrab ka istemal mana hai.</li></ul>
<p>Copyright shikayat: GitHub issues par report karein.</p>""", "text"))

# Purane platform pages: home par bhejo (search / purane links ke liye)
OLD = ["youtube-video-downloader.html", "instagram-reels-downloader.html", "tiktok-video-downloader.html",
       "facebook-video-downloader.html", "twitter-video-downloader.html", "vpn-tor-video-downloader.html"]


def page(p):
    url = BASE + ("" if p["file"] == "index.html" else p["file"])
    navh = "".join(f'<a href="{f}"{" aria-current=page" if f == p["file"] else ""}>{n}</a>' for f, n in NAV)
    faqh = "".join(f"<details><summary>{html.escape(q)}{ic('chev')}</summary><p>{html.escape(a)}</p></details>" for q, a in p["faq"])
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
        solo = p["file"] == "faq.html"
        faq_block = sec(("" if solo else "<h2>Sawal</h2>") + f"<div>{faqh}</div>", "faq solo" if solo else "faq")
    home = p["file"] == "index.html"
    lead = f'<h1>{p["h1"]}</h1>{sub}{TOOL if p.get("tool") else ""}'
    if home:
        lead = f'<div class="lead">{lead}</div><div class="peek">{img("android-grab", lazy=False)}</div>'
    return f"""<!DOCTYPE html>
<html lang="ur-Latn" data-theme="dark">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{p['title']}</title>
<meta name="description" content="{p['desc']}">
<meta name="robots" content="index,follow,max-image-preview:large">
<link rel="canonical" href="{url}">
<meta name="theme-color" content="#032f3b" media="(prefers-color-scheme: dark)">
<meta name="theme-color" content="#50d4ee" media="(prefers-color-scheme: light)">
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
<link rel="preload" href="assets/fonts/onest.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="assets/style.css?v=3">
<script type="application/ld+json">{json.dumps(ld, ensure_ascii=False)}</script>
</head>
<body{" class=home" if home else ""}>
<header><div class="wrap bar"><a class="brand" href="index.html"><img src="assets/logo-192.png" alt="" width="28" height="28"><span>NexGrab</span></a>
<nav>{navh}</nav>
<button class="theme" id="theme" type="button" aria-label="Light / dark theme" title="Light / dark">{ic('sun', 'sun')}{ic('moon', 'moon')}</button></div></header>
<main>
<section class="hero"><div class="wrap">{lead}</div></section>
{p['body']}
{faq_block}
</main>
<footer><div class="wrap"><strong>NexGrab</strong><span>WSNex ki taraf se</span><ul><li><a href="downloads.html">Apps</a></li><li><a href="idm-alternative.html">IDM alternative</a></li><li><a href="extension-guide.html">Extension</a></li><li><a href="faq.html">FAQ</a></li><li><a href="privacy.html">Privacy</a></li></ul><p>NexGrab koi video store nahi karta. Sirf apne haq wala content download karein.</p></div></footer>
<script src="assets/app.js?v=3" defer></script>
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

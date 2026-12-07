"""docs/ (GitHub Pages) ke saare pages yahan se bante hain: python tools/build_site.py"""
import json, os, datetime
BASE = "https://nexgrabapk.github.io/"
OUT = os.path.join(os.path.dirname(__file__), "..", "docs")
REL = "https://github.com/Nexgrabapk/nexgrabapk.github.io/releases/latest"
DL = REL + "/download/"
TODAY = datetime.date.today().isoformat()

NAV = [("index.html", "Home"), ("youtube-video-downloader.html", "YouTube"),
       ("instagram-reels-downloader.html", "Instagram"), ("tiktok-video-downloader.html", "TikTok"),
       ("facebook-video-downloader.html", "Facebook"), ("downloads.html", "⬇ Downloads"),
       ("extension-guide.html", "Guide"), ("faq.html", "FAQ")]

PAGES = [
 dict(file="index.html", h1="Free Online <b>Video Downloader</b>",
  title="NexGrab - Free Video Downloader | YouTube, Instagram, TikTok, Facebook",
  desc="Download videos and MP3 from YouTube, Instagram, TikTok, Facebook, X and 1000+ sites free. HD 1080p, no login, no watermark. Works with VPN-only and Tor links.",
  kw="video downloader, online video downloader, youtube downloader, instagram reels download, tiktok downloader no watermark, facebook video download, mp3 converter, video download pakistan",
  sub="Link paste karo, video grab karo. YouTube, Instagram, TikTok, Facebook, X aur 1000+ sites. HD, MP3, bilkul free.",
  body="""
<h2>NexGrab kya hai?</h2>
<p>NexGrab ek free online video downloader hai. Koi bhi video link paste karein, quality chunein (1080p, 720p, 480p, 360p ya MP3) aur download karein. Na sign-up, na app zaroori, mobile aur PC dono par chalta hai.</p>
<div class="grid">
<div class="box"><h3>⚡ Tez aur HD</h3><p>1080p tak video aur 192 kbps MP3 audio.</p></div>
<div class="box"><h3>🌍 VPN wali videos</h3><p>Jo video sirf kisi aur mulk mein chalti hai, uska link bhi kaam karta hai. Aap ko VPN on nahi karna.</p></div>
<div class="box"><h3>🧅 Tor / .onion links</h3><p>Tor Browser wala .onion video link bhi seedha paste karein, NexGrab khud Tor se laata hai.</p></div>
<div class="box"><h3>📱 App + 💻 PC + 🧩 Extension</h3><p>Android app, Windows app aur Chrome/Edge extension: <a href="downloads.html">Downloads</a>.</p></div>
</div>
<h2>Kaise download karein (3 steps)</h2>
<ol><li>Video app ya website mein <b>Share → Copy link</b> karein.</li><li>Upar box mein link paste kar ke <b>Grab</b> dabayein.</li><li>Quality chun kar <b>Download</b> karein.</li></ol>
<h2>Supported websites</h2>
<p>YouTube (videos, Shorts), Instagram (Reels, posts, IGTV), TikTok (bina watermark), Facebook (videos, Reels), X / Twitter, Pinterest, Vimeo, Dailymotion, Reddit, Likee, aur koi bhi direct file link (.mp4, .mp3, .pdf, .zip).</p>
""", faq=[("Kya NexGrab free hai?","Haan, website bilkul free hai. Koi account ya login nahi chahiye."),
          ("VPN wali video kaise download karein?","VPN band kar ke wohi link NexGrab mein paste karein. NexGrab server khud doosre raaste (Tor) se video laata hai."),
          ("Kya mobile par chalta hai?","Haan, Android, iPhone aur PC ke kisi bhi browser mein chalta hai. Android ke liye NexGrab app bhi hai.")]),
 dict(file="youtube-video-downloader.html", h1="<b>YouTube</b> Video Downloader",
  title="YouTube Video Downloader - Download YouTube Videos & Shorts in HD, MP3 | NexGrab",
  desc="Free YouTube video downloader: save YouTube videos and Shorts in 1080p, 720p or convert to MP3. No app, no login. Works on mobile and PC.",
  kw="youtube video downloader, youtube shorts download, youtube to mp3, youtube video download hd, yt downloader, youtube downloader online free",
  sub="YouTube videos aur Shorts 1080p HD ya MP3 mein free download karein.",
  body="""
<h2>YouTube video kaise download karein</h2>
<ol><li>YouTube mein video kholein, <b>Share → Copy link</b>.</li><li>Link upar paste kar ke <b>Grab</b>.</li><li>1080p / 720p / 480p / 360p ya <b>MP3</b> chunein.</li></ol>
<h2>YouTube to MP3</h2><p>Gaane, naat, lectures ya podcast sirf audio mein chahiye? <b>MP3 Audio</b> chunein, 192 kbps quality milegi.</p>
<h2>YouTube Shorts</h2><p>Shorts ka link (youtube.com/shorts/...) bhi isi tarah kaam karta hai.</p>
<h2>Country-blocked YouTube video</h2><p>Agar video "not available in your country" dikhaye, to bhi link paste karein. NexGrab server doosre mulk ke raaste se video laane ki koshish karta hai.</p>
""", faq=[("YouTube Shorts download ho sakti hain?","Haan, Shorts ka link paste karein."),("Kitni quality milti hai?","1080p tak, aur MP3 audio 192 kbps.")]),
 dict(file="instagram-reels-downloader.html", h1="<b>Instagram</b> Reels Downloader",
  title="Instagram Reels Downloader - Download Instagram Videos, Reels & IGTV | NexGrab",
  desc="Download Instagram Reels, videos and IGTV in HD free. Paste the Instagram link and save to your phone or PC. No login needed for public posts.",
  kw="instagram reels download, instagram video downloader, reels downloader, insta video download, igtv download, instagram downloader online",
  sub="Instagram Reels, videos aur IGTV HD mein save karein.",
  body="""
<h2>Instagram Reel kaise download karein</h2>
<ol><li>Instagram mein Reel kholein, <b>⋯ / Share → Copy link</b>.</li><li>Link upar paste kar ke <b>Grab</b>.</li><li><b>Download</b> dabayein. Video phone ki gallery / Downloads mein aa jayegi.</li></ol>
<h2>Reel se sirf audio</h2><p>Reel ka gaana chahiye? <b>MP3 Audio</b> chunein.</p>
<p>Note: private accounts ki videos download nahi hotin. Sirf public posts aur Reels.</p>
""", faq=[("Private account ki reel download hogi?","Nahi, sirf public posts aur Reels."),("Quality kaisi hoti hai?","Jo quality Instagram par upload hui, wohi milti hai.")]),
 dict(file="tiktok-video-downloader.html", h1="<b>TikTok</b> Downloader (No Watermark)",
  title="TikTok Video Downloader Without Watermark - Free HD | NexGrab",
  desc="Download TikTok videos without watermark in HD, or save TikTok sound as MP3. Free, fast, no app needed.",
  kw="tiktok downloader, tiktok video download without watermark, tiktok no watermark, tiktok mp3, snaptik alternative, tiktok download hd",
  sub="TikTok videos bina watermark ke HD mein download karein.",
  body="""
<h2>TikTok video bina watermark</h2>
<ol><li>TikTok mein video par <b>Share → Copy link</b>.</li><li>Link paste kar ke <b>Grab</b>.</li><li><b>Best</b> quality chunein, watermark ke baghair file milegi.</li></ol>
<h2>TikTok sound MP3</h2><p>TikTok ka audio chahiye? <b>MP3 Audio</b> chunein.</p>
""", faq=[("Watermark hat jata hai?","Jahan TikTok original file deta hai, wahan bina watermark milti hai.")]),
 dict(file="facebook-video-downloader.html", h1="<b>Facebook</b> Video Downloader",
  title="Facebook Video Downloader - Download FB Videos & Reels in HD | NexGrab",
  desc="Download Facebook videos, Reels and Watch videos in HD or SD for free. Paste the Facebook link and save instantly.",
  kw="facebook video downloader, fb video download, facebook reels download, fb downloader hd, download facebook video online",
  sub="Facebook videos aur Reels HD mein download karein.",
  body="""
<h2>Facebook video kaise download karein</h2>
<ol><li>Video par <b>Share → Copy link</b>.</li><li>Link paste kar ke <b>Grab</b>.</li><li>HD ya SD chunein aur <b>Download</b>.</li></ol>
<p>fb.watch short links bhi chalte hain. Private group ki videos download nahi hotin.</p>
""", faq=[("fb.watch link chalta hai?","Haan.")]),
 dict(file="twitter-video-downloader.html", h1="<b>X / Twitter</b> Video Downloader",
  title="Twitter (X) Video Downloader - Save X Videos & GIFs in HD | NexGrab",
  desc="Download videos and GIFs from X (Twitter) in HD for free. Paste the tweet link and download in seconds.",
  kw="twitter video downloader, x video downloader, download twitter video, twitter gif download, x.com video download",
  sub="X (Twitter) ki videos aur GIFs HD mein save karein.",
  body="""<h2>X / Twitter video download</h2><ol><li>Tweet par <b>Share → Copy link</b>.</li><li>Link paste kar ke <b>Grab</b>.</li><li>Quality chun kar <b>Download</b>.</li></ol>""", faq=[]),
 dict(file="vpn-tor-video-downloader.html", h1="VPN & <b>Tor</b> Link Downloader",
  title="Download Geo-Blocked & Tor (.onion) Video Links Without VPN | NexGrab",
  desc="Video only plays with a VPN? Paste the link in NexGrab with VPN off. NexGrab also downloads .onion (Tor) video links without Tor Browser.",
  kw="download geo blocked video, video not available in your country download, download video without vpn, onion video downloader, tor video download",
  sub="VPN ke baghair geo-blocked videos, aur Tor (.onion) links download karein.",
  body="""
<h2>VPN wali video</h2>
<p>Aap ne VPN on kar ke koi video dekhi, link copy kiya, phir VPN band kar diya? Koi masla nahi. Woh link NexGrab mein paste karein. NexGrab ka server pehle seedha try karta hai, aur agar video aap ke mulk mein band ho to khud doosre raaste (Tor network) se laata hai.</p>
<h2>Tor (.onion) video link</h2>
<p>.onion link ke liye Tor Browser kholne ki zaroorat nahi. Link yahan paste karein, NexGrab server Tor se file laa kar aap ko normal download de deta hai. Tor slow hota hai, is liye thora intezar karein.</p>
<p><b>Note:</b> sirf woh content download karein jis ka aap ko haq ho. Ghair-qanooni content ke liye NexGrab use na karein.</p>
""", faq=[("Mujhe VPN on rakhna hoga?","Nahi, VPN band kar ke link paste karein."),("Tor link mein zyada time kyun?","Tor network kai servers se guzarta hai, is liye slow hota hai.")]),
 dict(file="downloads.html", h1="NexGrab <b>Downloads</b>",
  title="Download NexGrab - Android APK, Windows PC App & Browser Extension (Free)",
  desc="Download NexGrab free: Android APK, Windows PC app (setup .exe) and Chrome / Edge browser extension. One-click video downloader with in-app updates.",
  kw="nexgrab apk, video downloader apk, video downloader for pc, video downloader windows, video downloader extension chrome, youtube downloader extension, edge video downloader extension",
  sub="Teeno free: phone ke liye APK, PC ke liye Setup, aur browser extension.",
  body=f"""
<div class="dl">
<div class="dlc"><h3><span class="ic">📱</span> Android App</h3><p>Browser 🌐 (tabs, page ki har video/image naam ke saath), built-in Tor 🧅, ek saath kai downloads ⚡, background, WhatsApp share. Android 7+.</p>
<a class="btn" href="{DL}NexGrab-Android.apk">⬇ APK - Har phone</a>
<a class="btn ghost" href="{DL}NexGrab-Android-arm64.apk">⬇ APK - 64-bit phone (chhoti)</a>
<a class="alt" href="{DL}NexGrab-Android-arm32.apk">Purana 32-bit phone? Chhoti APK</a></div>
<div class="dlc"><h3><span class="ic">💻</span> Windows PC</h3><p>Windows 10 / 11 app. Setup chalao, Next → Install. Andar se extension bhi mil jati hai.</p>
<a class="btn" href="{DL}NexGrab-Windows-Setup.exe">⬇ Setup .exe</a>
<a class="alt" href="extension-guide.html">PC app se extension kaise lein?</a></div>
<div class="dlc"><h3><span class="ic">🧩</span> Browser Extension</h3><p>Chrome / Edge: YouTube, Instagram, TikTok par "⬇ NexGrab" button.</p>
<a class="btn" href="{DL}NexGrab-Extension.zip">⬇ Extension (.zip)</a>
<a class="alt" href="extension-guide.html">Install guide (4 steps)</a></div>
</div>
<h2>Android APK kaise install karein</h2>
<ol><li>Upar se APK download karein.</li><li>Kholein, "Install unknown apps" ki ijazat dein.</li><li>Install. Naya version aane par app khud <b>Update</b> dikhayegi.</li></ol>
<h2>Windows app kaise install karein</h2>
<ol><li>Setup .exe download kar ke chalayein.</li><li>Windows "Unknown publisher" dikhaye to <b>More info → Run anyway</b>.</li><li>Next → Install. Desktop par NexGrab icon aa jayega.</li></ol>
<p class="small">Sab files GitHub Releases se aati hain. Purane versions: <a href="{REL}">Releases</a>.</p>
""", faq=[("APK kaunsi lun?","Pata na ho to \"Har phone\" wali lein, woh har Android 7+ phone par chalti hai. 64-bit wali chhoti hai; agar \"not compatible\" aaye to Har phone wali lein."),
          ("Windows 'Unknown publisher' kyun?","App abhi paid code-signing certificate ke baghair hai. More info → Run anyway dabayein.")]),
 dict(file="extension-guide.html", h1="Extension <b>Install Guide</b>",
  title="How to Install NexGrab Extension in Chrome & Edge - Step by Step Guide",
  desc="Step-by-step guide to add the NexGrab video downloader extension to Chrome or Microsoft Edge, from the PC app or the zip file.",
  kw="install chrome extension manually, load unpacked extension, video downloader extension install, edge extension install guide",
  sub="Chrome ya Edge mein NexGrab extension 4 steps mein.",
  body=f"""
<h2>Tareeqa 1: PC app se (sab se aasaan)</h2>
<ol><li><a href="downloads.html">NexGrab Windows app</a> install kar ke kholein.</li><li><b>Settings → Browser Extension</b> mein <b>"Downloads folder mein rakho"</b> dabayein, ya <b>"Jagah khud chuno"</b> se apna folder chunein.</li><li>Extension ka folder <b>NexGrab-Extension</b> ban jayega, aur app saath mein guide dikhayegi.</li></ol>
<h2>Tareeqa 2: zip file se</h2>
<ol><li><a href="{DL}NexGrab-Extension.zip">NexGrab-Extension.zip</a> download karein.</li><li>Zip par right-click → <b>Extract All</b>.</li></ol>
<h2>Browser mein add karein (dono tareeqon ke baad)</h2>
<div class="steps">
<div class="st"><b>1</b><p>Address bar mein likhein: <code>chrome://extensions</code><br>(Edge: <code>edge://extensions</code>)</p></div>
<div class="st"><b>2</b><p>Upar right side <b>Developer mode</b> ON karein.</p></div>
<div class="st"><b>3</b><p><b>Load unpacked</b> dabayein aur <b>NexGrab-Extension</b> folder chunein (jis mein manifest.json hai).</p></div>
<div class="st"><b>4</b><p>Ho gaya! Video page par neeche <b>⬇ NexGrab</b> button, aur kisi link par right-click → <b>NexGrab se download karo</b>.</p></div>
</div>
<p class="small">Extension ka folder delete na karein, warna browser extension band kar dega.</p>
""", faq=[("Developer mode safe hai?","Haan, is se sirf aap apni chuni hui extension load kar sakte hain."),("Chrome Web Store par kab aayegi?","Jald. Tab tak yeh tareeqa bilkul theek kaam karta hai.")]),
 dict(file="faq.html", h1="Aksar <b>Sawal</b> (FAQ)",
  title="NexGrab FAQ - Video Download Help, Formats, Safety",
  desc="Answers about NexGrab video downloader: supported sites, quality, MP3, VPN and Tor links, Android app, safety and privacy.",
  kw="video downloader faq, how to download videos, nexgrab help",
  sub="Video download ke baare mein aam sawal.", body="", faq=[
   ("Kya NexGrab safe hai?","Haan. Website par koi ads ya extra software nahi. Aap ki video sirf aap ke device par save hoti hai."),
   ("Video kahan save hoti hai?","Phone par Downloads folder mein; Android app mein Download/NexGrab folder."),
   ("Download start nahi ho raha?","Server pehle video tayyar karta hai. Lambi video mein 1-2 minute lag sakte hain. Server so raha ho to pehli dafa 1 minute zyada lagta hai."),
   ("Kya copyright wali video download kar sakte hain?","Sirf apni ya ijazat wali videos, ya personal use ke liye jahan qanoon ijazat de. Doosron ka content dobara upload na karein."),
   ("Private videos?","Private / login wali videos support nahi hotin."),
   ("VPN aur Tor links?","Haan, dekhein: VPN & Tor page."),
   ("PC aur extension?","Downloads page par Windows Setup aur Chrome/Edge extension, aur Guide page par install ka tareeqa.")]),
]
EXTRA_NAV = [("twitter-video-downloader.html","X / Twitter"),("vpn-tor-video-downloader.html","VPN & Tor links")]

TOOL = """<div class="box"><div class="row"><input id="url" type="url" inputmode="url" placeholder="Video link yahan paste karein..." aria-label="Video link">
<button class="btn ghost" id="paste" type="button">Paste</button><button class="btn" id="go" type="button">Grab ⚡</button></div>
<div id="msg" class="msg"></div>
<div id="result" class="result"><img id="thumb" alt="" loading="lazy"><div><h3 id="title"></h3><div id="meta" class="meta"></div><div id="q" class="q"></div></div></div></div>"""

CTA = """<div class="cta"><a href="downloads.html">📱 Android APK</a><a href="downloads.html">💻 Windows PC</a><a href="extension-guide.html">🧩 Browser Extension</a></div>"""

def page(p):
    url = BASE + ("" if p["file"] == "index.html" else p["file"])
    navh = "".join(f'<a href="{f}">{n}</a>' for f, n in NAV)
    tags = "".join(f'<a href="{f}">{n}</a>' for f, n in NAV[1:5] + EXTRA_NAV if f != p["file"])
    faqh = "".join(f"<details><summary>{q}</summary><p>{a}</p></details>" for q, a in p["faq"])
    ld = [{"@context": "https://schema.org", "@type": "WebApplication", "name": "NexGrab", "url": url,
           "applicationCategory": "MultimediaApplication", "operatingSystem": "Any",
           "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"},
           "description": p["desc"], "publisher": {"@type": "Organization", "name": "WSNex"}}]
    if p["faq"]:
        ld.append({"@context": "https://schema.org", "@type": "FAQPage", "mainEntity": [
            {"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": a}} for q, a in p["faq"]]})
    if p["file"] != "index.html":
        ld.append({"@context": "https://schema.org", "@type": "BreadcrumbList", "itemListElement": [
            {"@type": "ListItem", "position": 1, "name": "NexGrab", "item": BASE},
            {"@type": "ListItem", "position": 2, "name": p["title"].split(" - ")[0], "item": url}]})
    show_tool = p["file"] not in ("downloads.html", "extension-guide.html", "faq.html", "privacy.html")
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{p['title']}</title>
<meta name="description" content="{p['desc']}">
<meta name="keywords" content="{p['kw']}">
<meta name="robots" content="index,follow,max-image-preview:large">
<link rel="canonical" href="{url}">
<meta name="theme-color" content="#0a0b14">
<link rel="icon" type="image/png" href="favicon.png">
<link rel="apple-touch-icon" href="assets/logo-192.png">
<link rel="manifest" href="manifest.webmanifest">
<meta property="og:type" content="website"><meta property="og:site_name" content="NexGrab">
<meta property="og:title" content="{p['title']}"><meta property="og:description" content="{p['desc']}">
<meta property="og:url" content="{url}"><meta property="og:image" content="{BASE}assets/og.png">
<meta name="twitter:card" content="summary_large_image"><meta name="twitter:title" content="{p['title']}">
<meta name="twitter:description" content="{p['desc']}"><meta name="twitter:image" content="{BASE}assets/og.png">
<link rel="stylesheet" href="assets/style.css">
<script type="application/ld+json">{json.dumps(ld, ensure_ascii=False)}</script>
</head>
<body>
<header><div class="wrap"><a class="brand" href="index.html"><img src="assets/logo-192.png" alt="NexGrab logo"><span>NexGrab</span></a><nav>{navh}</nav></div></header>
<main class="wrap">
<section class="hero"><h1>{p['h1']}</h1><p class="sub">{p['sub']}</p></section>
{TOOL if show_tool else ''}
{CTA if p['file']=='index.html' else ''}
<div class="tags">{tags}</div>
{p['body']}
{('<h2>Sawal / FAQ</h2>' + faqh) if faqh and p['file']!='faq.html' else faqh}
</main>
<footer><div class="wrap">© NexGrab by WSNex · <a href="faq.html">FAQ</a> · <a href="downloads.html">Downloads</a> · <a href="extension-guide.html">Extension Guide</a> · <a href="privacy.html">Privacy</a><br>NexGrab koi video store nahi karta. Sirf apne haq wala content download karein.</div></footer>
{'<script src="assets/app.js" defer></script>' if show_tool else ''}
</body>
</html>
"""

PRIVACY = dict(file="privacy.html", h1="Privacy & <b>Terms</b>", title="NexGrab Privacy Policy & Terms",
  desc="NexGrab privacy policy and terms of use.", kw="nexgrab privacy", sub="", faq=[], body="""
<h2>Privacy</h2><p>NexGrab koi account nahi banata, aur aap ke links ya downloads ka record nahi rakhta. Video seedha aap ke device par jati hai.</p>
<h2>Istemal ki shartein</h2><ul><li>Sirf woh content download karein jis ka aap ko haq ya ijazat ho.</li><li>Doosron ka copyright content dobara upload ya bechna mana hai.</li><li>Ghair-qanooni content ke liye NexGrab ka istemal mana hai.</li></ul>
<p>Copyright shikayat: GitHub issues par report karein, content link hata diya jayega.</p>""")

all_pages = PAGES + [PRIVACY]
for p in all_pages:
    with open(os.path.join(OUT, p["file"]), "w", encoding="utf-8") as f:
        f.write(page(p))
with open(os.path.join(OUT, "sitemap.xml"), "w") as f:
    f.write('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n')
    for p in all_pages:
        u = BASE + ("" if p["file"] == "index.html" else p["file"])
        pr = "1.0" if p["file"] == "index.html" else ("0.3" if p["file"] == "privacy.html" else "0.8")
        f.write(f"  <url><loc>{u}</loc><lastmod>{TODAY}</lastmod><changefreq>weekly</changefreq><priority>{pr}</priority></url>\n")
    f.write("</urlset>\n")
open(os.path.join(OUT, "robots.txt"), "w").write(f"User-agent: *\nAllow: /\n\nSitemap: {BASE}sitemap.xml\n")
json.dump({"name": "NexGrab - Video Downloader", "short_name": "NexGrab", "start_url": "./", "display": "standalone",
           "background_color": "#0a0b14", "theme_color": "#0a0b14",
           "icons": [{"src": "assets/logo-192.png", "sizes": "192x192", "type": "image/png"},
                     {"src": "assets/logo-512.png", "sizes": "512x512", "type": "image/png"}]},
          open(os.path.join(OUT, "manifest.webmanifest"), "w"), indent=1)
open(os.path.join(OUT, ".nojekyll"), "w").write("")
open(os.path.join(OUT, "download-app.html"), "w").write('<!DOCTYPE html><meta charset="utf-8"><link rel="canonical" href="'+BASE+'downloads.html"><meta http-equiv="refresh" content="0;url=downloads.html"><title>NexGrab Downloads</title><a href="downloads.html">Downloads</a>')
open(os.path.join(OUT, "404.html"), "w").write('<!DOCTYPE html><meta charset="utf-8"><meta http-equiv="refresh" content="0;url=./"><title>NexGrab</title><a href="./">NexGrab</a>')
print("pages:", len(all_pages))

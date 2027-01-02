"""docs/ (GitHub Pages) ke saare pages yahan se bante hain: python tools/build_site.py

Website ka kaam sirf app download karwana hai (online paste box hata diya gaya).
Naya release: tools/release.json badlein. Browser mein version / size / SHA256 khud GitHub se taza hote hain.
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
             screenshot=shots[:2], fileSize=size("NexGrab-Android.apk").replace(" ", ""))
    w = dict(common, name="NexGrab for Windows", operatingSystem="Windows 10, Windows 11", downloadUrl=DL + "NexGrab-Windows-Setup.exe",
             screenshot=shots[2:])
    a["softwareVersion"] = REL_INFO["tag"].lstrip("v")
    w["softwareVersion"] = VER or a["softwareVersion"]
    return [a, w]

NAV = [("index.html", "Home"), ("downloads.html", "Apps"), ("extension-guide.html", "Extension"), ("faq.html", "FAQ")]

# Dark/light: page paint hone se pehle (flash na ho)
THEME_BOOT = """<script>(function(){try{var t=localStorage.getItem('nx-theme');if(!t)t=matchMedia('(prefers-color-scheme: light)').matches?'light':'dark';document.documentElement.dataset.theme=t}catch(e){document.documentElement.dataset.theme='dark'}})()</script>"""

REL_INFO = json.load(open(os.path.join(os.path.dirname(__file__), 'release.json'), encoding='utf-8'))
AX = json.load(open(os.path.join(os.path.dirname(__file__), 'astryx_parts.json'), encoding='utf-8'))
AK, WN, XT = "NexGrab-Android.apk", "NexGrab-Windows-Setup.exe", "NexGrab-Extension.zip"
MONTHS = "January February March April May June July August September October November December".split()

def dt(d):
    y, m, x = d.split("-")
    return f"{int(x)} {MONTHS[int(m) - 1]} {y}"

def size(f):
    b = REL_INFO["files"][f]["size"]
    return f"{b / 1e6:.0f} MB" if b >= 1e6 else f"{b / 1e3:.0f} KB"

def live(f, k, v):
    return f'<span data-rel="{f}" data-k="{k}">{v}</span>'

BADGE = f'<span class="ax">{AX["badge"]}</span>'

APPS = f"""<div class="get">
<a href="{DL}{AK}">{ic('phone')}<span><b>Android app</b><small>Android 7 ya naya, {live(AK, 'size', size(AK))}</small></span>{ic('down')}</a>
<a href="{DL}{WN}">{ic('pc')}<span><b>Windows PC</b><small>Windows 10 / 11, {live(WN, 'size', size(WN))}</small></span>{ic('down')}</a>
<a href="extension-guide.html">{ic('ext')}<span><b>Chrome / Edge</b><small>Video par seedha Download button</small></span>{ic('next')}</a>
</div>"""

HERO_GET = f"""<div class="cta" id="cta">
<a class="btn" data-os="android" href="{DL}{AK}">{ic('phone')}<span>Android app<small>{live(AK, 'size', size(AK))}</small></span></a>
<a class="btn alt" data-os="windows" href="{DL}{WN}">{ic('pc')}<span>Windows PC<small>{live(WN, 'size', size(WN))}</small></span></a>
<a class="more" href="extension-guide.html">Chrome / Edge extension</a>
</div>
<p class="hint">Free. Android 7+ (version {live('', 'tag', REL_INFO['tag'].lstrip('v'))}), Windows 10 / 11 (version {VER}).</p>"""

def file_row(name, f):
    x = REL_INFO["files"][f]
    return (f'<div class="file"><h3>{name}</h3><p><a href="{DL}{f}">{f}</a></p>'
            f'<dl><dt>Size</dt><dd>{live(f, "size", size(f))}</dd><dt>Tareekh</dt><dd>{live(f, "date", dt(x["date"]))}</dd>'
            f'<dt>SHA256</dt><dd><code>{live(f, "sha", x["sha"])}</code></dd></dl></div>')

FILES = '<div class="files">' + file_row("Android", AK) + file_row("Windows", WN) + file_row("Chrome / Edge extension", XT) + "</div>"

F_ANDROID = [("Player", "Video aur gaane app mein, landscape aur 2x speed"),
             ("ZIP / RAR", "Andar ki video baghair nikale chalayein"),
             ("Share se seedha", "YouTube waghera ke Share menu mein NexGrab")]
F_WINDOWS = [("Alag windows", "Har download ki apni choti window, IDM jaisi"),
             ("Speed limiter", "Har file ki had KB/sec mein, on / off"),
             ("Speed balancer", "Kai files ho to speed sab mein barabar")]
F_BOTH = [('<a href="youtube-playlist-download.html">YouTube playlist</a>', "Poori playlist ya mix ek button se list mein"),
          ('<a href="bulk-video-download.html">Links ki list / Excel</a>', "Kai links ek saath dalein, quality ek dafa chunein"),
          ("Kai downloads ek saath", "Kitni chalein, Settings mein khud chunein")]
PHONES = f'<figure><div class="phones">{img("android-downloads")}{img("android-grab")}</div><figcaption>Android: link paste, quality chunein, kai downloads ek saath</figcaption></figure>'

GUIDES = [("android-apk-install.html", "APK install karein", "Android par 4 qadam, warning ka matlab"),
          ("youtube-playlist-download.html", "Poori playlist ek saath", "List banayein, jo nahi chahiye hata dein"),
          ("bulk-video-download.html", "Kai links ek saath", "Paste, Excel ya CSV file se"),
          ("windows-download-manager.html", "Windows download manager", "Speed limit, folder, Pause / Resume"),
          ("supported-sites.html", "Kaunsi sites chalti hain", "Har site ki had ke saath"),
          ("is-nexgrab-safe.html", "NexGrab safe hai?", "SHA256, permissions, warnings")]

def guides(skip=""):
    return '<h2>Guides</h2><ul class="guides">' + "".join(
        f'<li><a href="{f}">{t}</a><span>{d}</span></li>' for f, t, d in GUIDES if f != skip) + "</ul>"

def steps(items):
    return '<ol class="steps">' + "".join(f"<li><div>{x}</div></li>" for x in items) + "</ol>"

def figure3d(k, label):
    return f'<div class="figbox" data-fig="{k}" data-label="{label}"></div>'

def text(x):
    return f'<div class="text">{x}</div>'

GET_BAND = lambda skip="": sec(f"<h2>NexGrab download karein</h2><div class=\"gap\">{APPS}</div>") + sec(guides(skip))

PAGES = [
 dict(file="index.html", h1="Video download karne wala free app",
  title="NexGrab: Free Video Downloader App for Android and PC",
  desc="NexGrab free app: 1000+ sites se video 1080p tak, MP3 192 kbps, poori playlist aur bulk links. Android APK, Windows PC aur Chrome / Edge extension.",
  sub="Share ya link paste karein, quality chunein, save. Android, PC aur browser, teeno ke liye.",
  lead=HERO_GET, body="\n".join([
   sec(ul([("HD aur MP3", "1080p tak video, 192 kbps audio"), ("1000+ sites", '<a href="supported-sites.html">YouTube, Instagram, TikTok, Facebook, X</a> aur baqi'),
           ("Tor app ke andar", "Band sites aur .onion links, Orbot ke baghair")], "cols")),
   sec("<h2>App mein teen qadam</h2>" + ul([("Share", "Video par Share, phir NexGrab. Ya link copy karein"), ("Quality", "1080p, 720p, 480p ya MP3 chunein"),
           ("Download", "Phone lock ho tab bhi chalta rehta hai")], "cols how", "ol")),
   sec(f'<figure><div class="win">{img("pc-window")}</div><figcaption>{SHOTS["pc-window"][1]}</figcaption></figure><div><h2>PC par IDM jaisa download manager</h2>{ul(F_WINDOWS)}<a class="btn" href="{DL}{WN}">{ic("down")}Windows ke liye</a></div>', "duo"),
   sec(f'<div><h2>Phone par apna player bhi</h2>{ul(F_ANDROID)}<a class="btn" href="{DL}{AK}">{ic("down")}Android ke liye</a></div>{PHONES}', "duo flip"),
   sec(f'<div><h2>Poori list ek saath</h2>{ul(F_BOTH)}</div>{figure3d("slow", "Dabbe ek belt par line mein chal rahe hain")}', "both mid"),
   sec(guides()),
  ]), faq=[("Kya NexGrab free hai?", "Haan, bilkul free. Koi NexGrab account ya login nahi chahiye."),
          ("Website par link paste karne wala box kahan gaya?", "Ab download sirf app se hota hai. App phone ya PC par khud video nikalti hai, is liye playlist, kai links aur Pause / Resume sab wahin milta hai."),
          ("Instagram / Facebook ke liye alag app chahiye?", "Nahi. Har link isi app mein paste karein, NexGrab khud pehchanta hai ke link kis site ka hai."),
          ("Poori YouTube playlist download hoti hai?", 'Haan. Playlist ka link paste karein ya extension mein "Poori playlist" dabayein, phir jo videos nahi chahiye hata dein.'),
          ("iPhone par chalta hai?", "Nahi. NexGrab Android, Windows aur Chrome / Edge ke liye hai.")]),

 dict(file="downloads.html", h1="NexGrab download: APK aur Windows setup", crumb="Apps",
  title="Download NexGrab APK and Windows Setup, Latest Version",
  desc="NexGrab ka latest Android APK, Windows 10 / 11 setup aur Chrome / Edge extension. Har file ka size, tareekh aur SHA256 ek jagah.",
  sub="Phone, PC aur browser, teeno free.", body="\n".join([
   sec(f'<div class="bar2"><h2>Version {live("", "tag", REL_INFO["tag"].lstrip("v"))}</h2>{BADGE}<a href="changelog.html">Is mein kya naya hai</a></div><div class="gap">{APPS}</div>'),
   sec("""<div><h2>Android par install</h2><ol class="num"><li>APK download kar ke kholein, "Install unknown apps" ki ijazat dein.</li><li>Install. Naya version aaye to app khud <b>Update</b> dikhati hai.</li></ol><p class="gap"><a href="android-apk-install.html">Poori APK guide</a></p></div>
<div><h2>Windows par install</h2><ol class="num"><li>Setup chalayein. Windows "Unknown publisher" dikhaye to <b>More info</b>, phir <b>Run anyway</b>.</li><li>Next, phir Install. App tray mein chalti hai aur Chrome ke downloads pakad leti hai.</li></ol><p class="gap"><a href="windows-download-manager.html">Windows app ki guide</a></p></div>""", "both"),
   sec(f'<h2>Files ki tafseel</h2><p class="lede">SHA256 se dekhein ke aap ki file wohi hai jo hum ne banayi. <a href="is-nexgrab-safe.html#sha256">Tareeqa</a></p>{FILES}<p class="small gap">Sab files GitHub Releases se aati hain. <a href="{REL}">Purane versions</a></p>'),
   sec(f'{fig("pc-main")}<div><h2>PC par IDM jaisa</h2>{ul(F_WINDOWS)}</div>', "duo"),
   sec(f'<div><h2>Phone par apna player bhi</h2>{ul(F_ANDROID)}</div>{PHONES}', "duo flip"),
   sec(guides()),
  ]), faq=[("Install nahi ho rahi?", "Phone mein purani NexGrab ho to pehle uninstall kar ke nayi install karein."),
          ("Windows 'Unknown publisher' kyun?", "App abhi paid code-signing certificate ke baghair hai. More info → Run anyway.")]),

 dict(file="extension-guide.html", h1="Chrome aur Edge extension lagayein", crumb="Extension",
  title="NexGrab Chrome and Edge Extension: Install Guide",
  desc="NexGrab video downloader extension Chrome ya Edge mein kaise lagayein, aur browser se video seedha PC app mein kaise bhejein. 4 qadam.",
  sub="4 qadam, phir har video par Download button.", body=sec(steps([
   f'<p>NexGrab PC app mein left side <b>Browser Extension</b> dabayein. Folder <code>Downloads\\NexGrab-Extension</code> ban kar khul jayega.</p><p class="small">Ya <a href="{DL}{XT}">zip file</a> download kar ke Extract karein.</p>',
   "<p>Address bar mein <code>chrome://extensions</code> likhein (Edge: <code>edge://extensions</code>).</p>",
   "<p>Upar <b>Developer mode</b> on karein, phir <b>Load unpacked</b> dabayein.</p>",
   "<p><b>NexGrab-Extension</b> folder chunein. Ab video par <b>Download</b> button aata hai aur Chrome ke downloads NexGrab mein jate hain.</p>"])
   + '<p class="small">Extension ka folder delete na karein. Naya version lagane ke baad khule pages ek dafa refresh (F5) kar lein.</p>') + sec(guides()),
  faq=[("Developer mode safe hai?", "Haan, is se sirf aap ki chuni hui extension load hoti hai."),
       ("PC app ke baghair extension chalti hai?", "Extension video pakad kar NexGrab PC app ko bhejti hai, is liye PC app install honi chahiye.")]),

 dict(file="faq.html", h1="NexGrab: aksar sawal", crumb="FAQ",
  title="NexGrab FAQ: Safe hai? APK kaise install karein?",
  desc="NexGrab ke aam sawal: install warning kyun aati hai, video kahan save hoti hai, playlist, YouTube ki rok, private videos aur copyright.",
  sub="", body="", faq=[
   ("Kya NexGrab safe hai?", "App mein koi extra software nahi aata. Har file ka SHA256 aur permissions ki wajah 'NexGrab safe hai?' page par likhi hai, khud check kar sakte hain."),
   ("Video kahan save hoti hai?", "Android app mein Download/NexGrab, PC app mein jo folder aap chunein."),
   ('"YouTube ne rok diya" / "not a bot" kyun aata hai?', "YouTube kabhi kabhi poore internet connection (IP) ko thori der ke liye rok deta hai. Mobile data ya hotspot se try karein, ya kuch der baad dobara. Baar baar na dabayein."),
   ("ZIP, PDF ya APK kaise khulegi?", "Download ke baad Open dabayein, file apni default app mein khulti hai. Android par APK ke saath Install ka button aata hai."),
   ("Phone lock karne se download ruk jata hai?", "Nahi, notification ke saath peeche chalta rehta hai. Kisi phone mein ruke to Settings mein battery ki pabandi NexGrab ke liye hata dein."),
   ("Net toot jaye to?", "Jitni file aa chuki hai wo rehti hai, net wapas aate hi wahin se aage chalti hai."),
   ("Private videos?", "Jin accounts ko aap khud follow karte hain un ki video, app mein apna account connect kar ke ho sakti hai. Public video ke liye login nahi chahiye."),
   ("Copyright?", "Sirf apni ya ijazat wali videos download karein. Doosron ka content dobara upload ya bechna mana hai.")]),

 dict(file="idm-alternative.html", h1="IDM ka free alternative, PC aur Android par", crumb="IDM alternative",
  title="Free IDM Alternative for PC and Android: NexGrab",
  desc="IDM Android par nahi chalta. NexGrab free, IDM jaisa download manager hai: Pause / Resume, speed limiter, kai downloads ek saath. Seedha muqabla.",
  sub="IDM jaisa download manager, bilkul free.", body="\n".join([
   sec(text("""<h2>Kya IDM Android ke liye hai?</h2><p>Nahi. <b>IDM (Internet Download Manager)</b> sirf Windows par chalta hai aur trial ke baad paid hai. Play Store ya APK sites par "IDM" naam ki apps IDM banane wali company ki nahi.</p>
<p>NexGrab IDM ka Android version nahi, ek alag free app hai jo wohi kaam karti hai: browser ke downloads pakadna, folder poochna, aur toote download ko wahin se chalana. It is a free download manager for Windows and Android that works like IDM.</p>""")),
   sec(f'<h2>NexGrab aur IDM ka muqabla</h2><div class="ax gap">{AX["table"]}</div>'),
   sec(fig("pc-main") + "<div><h2>IDM jaisi cheezein</h2>" + ul([
     ("Browser se pakad", "Chrome / Edge ke downloads khud NexGrab mein"), ("Naam aur folder", "Download se pehle poochta hai, IDM ki tarah"),
     ("Pause / Resume", "Net toote to wahin se aage"), ("Video par button", "Extension se har video par Download")]) + "</div>", "duo"),
   sec(ul([("Har file", "Video, MP3, zip, apk, pdf, sab"), ("Speed limiter", "Har file ki had KB/sec mein"), ("Speed balancer", "Kai files mein speed barabar")], "cols")),
   sec('<div><h2>Android bhi</h2><p class="lede">Phone par bhi wohi download manager, peeche chalne ke saath.</p></div>' + PHONES, "duo flip"),
   GET_BAND(),
   sec('<p class="small">IDM / Internet Download Manager Tonec Inc. ka trademark hai. NexGrab (WSNex) ka IDM se koi taluq nahi; yahan sirf muqabla dikhaya gaya hai.</p>')]),
  faq=[("Is NexGrab a free alternative to IDM?", "Haan. NexGrab Windows aur Android dono par free hai, koi trial ya serial key nahi."),
       ("Mobile mein IDM kaise chalayein?", "IDM ka Android app nahi hai. NexGrab ka Android app phone par wohi kaam karta hai: link paste, quality chunein, background mein download."),
       ("Chrome ke downloads NexGrab mein kaise?", "PC app install kar ke extension lagayein (Extension page). Phir Chrome ka har download NexGrab poochta hai, IDM ki tarah."),
       ("Download toot jaye to?", "Pause / Resume se wahin se aage chalta hai, shuru se nahi.")]),

 dict(file="youtube-playlist-download.html", h1="Poori playlist ek saath download karein", crumb="Playlist",
  title="YouTube Playlist Ek Saath Download Karein: NexGrab App",
  desc="YouTube playlist ya mix ek saath kaise save karein: link paste karein, poori list banayein, jo videos nahi chahiye hata dein, quality ek dafa chunein.",
  sub="Ek link se poori list, Android aur Windows dono par.", body="\n".join([
   sec(steps(["<p>Playlist ka link copy karein, ya YouTube ke <b>Share</b> menu mein <b>NexGrab</b> chunein.</p>",
     "<p>NexGrab mein link paste karein. Neeche <b>Poori playlist (sab videos)</b> ka button aata hai, usay dabayein.</p>",
     "<p>Videos ki list ban jati hai. Jo nahi chahiye wo hata dein. Jo pehle se list mein hain wo dobara nahi aate.</p>",
     "<p>Quality ya MP3 ek dafa chunein aur <b>Sab download karo</b> dabayein.</p>"])
     + '<p class="small">PC par extension lagi ho to YouTube page par hi "Poori playlist" ka button hai.</p>'),
   sec("<div><h2>Pehle ye jaan lein</h2>" + ul([
     ("Mix ki had", "YouTube mix khatam nahi hota, is liye us ke 50 videos tak aate hain"),
     ("Private playlist", "Sirf wohi list khulti hai jo link se sab dekh sakte hain"),
     ("Jagah", "50 videos 1080p mein kai GB ho sakte hain. Jagah kam ho to 480p ya MP3")]) + "</div><div><h2>Beech mein ruk jaye?</h2>" + ul([
     ("YouTube ki rok", "Bohat si videos jaldi jaldi poochne par YouTube thori der rok deta hai. Is liye list ek ek kar ke aage barhti hai"),
     ("Dobara chalayein", "Jo videos reh gayi hon wo list mein rehti hain, baad mein phir dabayein"),
     ("App band ho gayi", "List mehfooz rehti hai, kholne par baqi links wahin milte hain")]) + "</div>", "both"),
   GET_BAND("youtube-playlist-download.html")]),
  faq=[("Poori playlist MP3 mein ho sakti hai?", "Haan, quality ki jagah MP3 chunein, phir poori list audio mein aati hai."),
       ("Sirf kuch videos chahiye?", "List banne ke baad baqi videos hata dein, phir Sab download karo dabayein.")]),

 dict(file="bulk-video-download.html", h1="Kai videos ke links ek saath download", crumb="Bulk download",
  title="Bulk Video Downloader: Excel ya List se Kai Links Ek Saath",
  desc="Bohat se video links ek saath download karein: text paste karein, Excel ya CSV file dein, quality ek dafa chunein. NexGrab app, Android aur Windows.",
  sub="Paste karein ya Excel file dein, ek button se sab shuru.", body="\n".join([
   sec("<div>" + steps(["<p>NexGrab kholein aur <b>Zyada links ek saath (Excel / list)</b> dabayein.</p>",
     "<p><b>Links paste</b> dabayein, ya <b>Excel / CSV</b> se file chunein. File ya text mein jahan bhi link ho, NexGrab khud nikal leta hai.</p>",
     "<p>Quality ya MP3 ek dafa chunein. Ye sab links par lagti hai.</p>",
     "<p><b>Sab download karo</b> dabayein. Har link ke saamne uska haal likha aata hai.</p>"]) + "</div>" + figure3d("slow", "Dabbe ek belt par line mein chal rahe hain"), "both mid"),
   sec("<h2>List kaise kaam karti hai</h2>" + ul([
     ("Alag alag sites", "Ek hi list mein YouTube, TikTok aur Facebook ke links chalte hain"),
     ("Dohraye hue links", "Ek link do dafa ho to ek hi dafa list mein aata hai"),
     ("Kitni ek saath", "Settings mein khud chunein ke ek waqt mein kitni downloads chalein"),
     ("Jo na chale", "Us link ke saamne wajah likhi aati hai aur wo list mein rehta hai"),
     ("App band ho jaye", "Baqi links mehfooz rehte hain"),
     ("Excel ki shakal", "Koi khaas format nahi, links kisi bhi column mein ho sakte hain")], "cols gap")),
   GET_BAND("bulk-video-download.html")]),
  faq=[("Ek saath kitne links?", "List ki koi tay had nahi. Bohat lambi list mein sites khud raftaar rokti hain, is liye baari baari chalti hai."),
       ("Google Sheets se ho sakta hai?", "Haan. Sheet ko Excel ya CSV mein download karein, ya links wala column copy kar ke Links paste dabayein.")]),

 dict(file="android-apk-install.html", h1="NexGrab APK kaise install karein", crumb="APK install",
  title="APK Kaise Install Karein: NexGrab Android Guide",
  desc="Android par NexGrab APK install karne ke 4 qadam, 'Install unknown apps' aur Play Protect warning ka matlab, update ka tareeqa aur aam masle.",
  sub="4 qadam, Android 7 ya us se naye phone par.", body="\n".join([
   sec("<div>" + steps([f'<p><a href="{DL}{AK}">NexGrab-Android.apk</a> download karein ({live(AK, "size", size(AK))}).</p>',
     "<p>File kholein. Phone poochega ke ye browser apps install kar sakta hai ya nahi: <b>Settings</b> dabayein aur <b>Allow from this source</b> on karein.</p>",
     "<p>Wapas aa kar <b>Install</b> dabayein.</p>",
     "<p>Pehli dafa kholne par notification ki ijazat dein, taake download peeche chalta nazar aaye.</p>"]) + "</div>" + figure3d("phone", "Phone ki tehein: sheesha, board, battery aur cover"), "both mid"),
   sec("<div><h2>Warning kyun aati hai?</h2>" + text("""<p>NexGrab Play Store par nahi hai, is liye Android poochta hai ke aap is jagah se app lagana chahte hain ya nahi. Play Protect bhi kam istemal hone wali apps par scan ka kehta hai: scan hone dein.</p>
<p>APK sirf isi site ya hamare GitHub se lein. Shak ho to <a href="is-nexgrab-safe.html#sha256">SHA256 milayein</a>. Install ke baad "Allow from this source" band bhi kar sakte hain.</p>""") + "</div><div><h2>Install na ho to</h2>" + ul([
     ("App not installed", "Phone mein purani NexGrab ho to pehle usay uninstall karein. Us ki download ki hui files phone mein rehti hain"),
     ("Jagah kam hai", "Install ke waqt APK ke size se do teen guna jagah khali rakhein"),
     ("File adhoori hai", "Size upar likhe size se kam ho to dobara download karein")]) + "</div>", "both"),
   sec(text("<h2>Update kaise hoga?</h2><p>Naya version aane par app khud batati hai. <b>Update</b> dabayein, file app ke andar aati hai aur Install khul jata hai. Settings mein <b>Update check karo</b> se khud bhi dekh sakte hain. Aap ke connected accounts aur settings wahin rehte hain.</p>")),
   GET_BAND("android-apk-install.html")]),
  faq=[("arm64 ya arm32, kaunsi APK loon?", "Ek hi APK hai jo dono par chalti hai, chunne ki zaroorat nahi."),
       ("Root chahiye?", "Nahi.")]),

 dict(file="windows-download-manager.html", h1="Windows ke liye free download manager", crumb="Windows",
  title="Free Download Manager for Windows 10 and 11: NexGrab",
  desc="NexGrab Windows app: browser ke downloads pakadna, folder aur naam pehle chunna, har file ki speed limit, speed balancer, Pause / Resume. Free.",
  sub="Browser ke downloads pakadta hai, raftaar aap ke haath mein.", body="\n".join([
   sec(f'{fig("pc-dialog")}<div><h2>Download se pehle poochta hai</h2>' + ul([
     ("File ka naam", "Save hone se pehle badal dein"),
     ("Folder", "Video, music aur baqi files ka apna folder yaad rehta hai"),
     ("Download Later", "Abhi line mein rakhein, baad mein chalayein")]) + "</div>", "duo"),
   sec("<div><h2>Har file ki speed limit</h2>" + ul([
     ("Speed limiter", "Ek file ko 100, 250, 500 KB/sec ya 1, 2 MB/sec par rokein, baqi net doosre kaam ke liye"),
     ("Speed balancer", "Kai files chal rahi hon to raftaar sab mein barabar bant jati hai"),
     ("Pause / Resume", "Net ya bijli jaye to wahin se aage")]) + f"</div>{fig('pc-window')}", "duo flip"),
   sec("<h2>Roz ka istemal</h2>" + ul([
     ("Tray mein", "Windows ke saath khud chalu ho sakta hai aur chup kar baitha rehta hai"),
     ("Chrome aur Edge", '<a href="extension-guide.html">Extension</a> lagane ke baad downloads seedha yahan aate hain'),
     ("Poori tafseel", "Raftaar, baqi waqt aur har connection ki progress")], "cols gap")),
   sec(text(f"""<h2>"Windows protected your PC" aaye to</h2><p>Hamari setup file par abhi paid code-signing certificate nahi, is liye SmartScreen naye version par warning deta hai. Pehle file ka <a href="is-nexgrab-safe.html#sha256">SHA256 milayein</a>. Mil jaye to <b>More info</b>, phir <b>Run anyway</b>.</p>""")),
   GET_BAND("windows-download-manager.html")]),
  faq=[("Windows 7 ya 8 par chalega?", "NexGrab Windows 10 aur 11 ke liye hai."),
       ("IDM hatana zaroori hai?", "Nahi, lekin dono ek saath browser ke downloads pakrenge to takra sakte hain. Ek ki extension band rakhein.")]),

 dict(file="supported-sites.html", h1="NexGrab kaunsi sites par chalta hai", crumb="Sites",
  title="Supported Sites: Facebook, Instagram, TikTok, X, YouTube",
  desc="NexGrab app se Facebook video, Instagram reel, TikTok, X aur YouTube video kaise save karein, kis ke liye login chahiye aur kya nahi hota.",
  sub="1000+ sites. Bari sites ki asal had yahan likhi hai.", body="\n".join([
   sec('<ul class="jump">' + "".join(f'<li><a href="#{a}">{b}</a></li>' for a, b in (("facebook", "Facebook"), ("instagram", "Instagram"), ("tiktok", "TikTok"), ("x", "X"), ("youtube", "YouTube"), ("tor", "Tor"), ("baqi", "Baqi sites"))) + "</ul>"
     + '<div class="sites">' + "".join(f'<section id="{a}"><h2>{b}</h2><div>{c}</div></section>' for a, b, c in (
     ("facebook", "Facebook video", "<p>Video ke neeche <b>Share</b>, phir <b>Copy link</b>. fb.watch aur share wale chote links bhi chalte hain.</p><p>Public page ya profile ki video login ke baghair aati hai. Band group ya sirf doston wali video tabhi aayegi jab aap ka apna connected account usay dekh sakta ho.</p>"),
     ("instagram", "Instagram reel aur post", "<p>Reel par Share ka nishan, phir <b>Copy link</b>. Public reel pehle login ke baghair hi dhoondi jati hai.</p><p>Private account ki reel sirf tab aati hai jab aap usay follow karte hon aur app mein apna Instagram connect ho. Password Instagram ke apne page par likha jata hai, NexGrab ke paas nahi aata.</p>"),
     ("tiktok", "TikTok video", "<p><b>Share</b>, phir <b>Copy link</b>, aur NexGrab mein paste. Public video ke liye login nahi chahiye.</p><p>Jo video sirf followers ke liye ho wo nahi aati, app saaf likh deti hai ke post private hai.</p>"),
     ("x", "X (Twitter) video", "<p>Post ke Share se link copy karein. Public post login ke baghair aati hai.</p><p>Kai posts mein video nahi, sirf kisi doosri site ka link card hota hai. Us soorat mein app bata deti hai, phir asal site ka link paste karein.</p>"),
     ("youtube", "YouTube", '<p>Share menu mein seedha NexGrab chunein. Video 1080p tak, ya sirf audio. Poori list ke liye <a href="youtube-playlist-download.html">playlist wali guide</a> dekhein.</p><p>YouTube kabhi kabhi poore connection ko thori der rok deta hai aur "not a bot" likhta hai. Kuch der baad ya mobile data se try karein.</p>'),
     ("tor", "Tor aur .onion", "<p>Tor app ke andar hai, Orbot ya Tor Browser alag se nahi chahiye. Settings mein on karein to browser aur saari downloads Tor se jati hain. Ye aam net se ahista hota hai, aur pehli dafa jurne mein kuch minute lag sakte hain.</p>"),
     ("baqi", "Pinterest, Vimeo, Reddit, Snapchat aur baqi", "<p>Link paste karein, app khud dekhti hai ke page mein kaunsi video hai. Reddit aur Snapchat ki public posts login ke baghair chalti hain.</p><p>Kisi file ka seedha link ho (zip, pdf, apk, mp4, mp3) to wo apne asli naam ke saath download hoti hai. Netflix jaisi DRM wali services nahi chaltin.</p>"))) + "</div>"),
   GET_BAND("supported-sites.html")]),
  faq=[("Kisi site ka link na chale to?", "App update karein aur dobara try karein, sites apna tareeqa badalti rehti hain. Phir bhi na chale to GitHub issues par link likh dein.")]),

 dict(file="is-nexgrab-safe.html", h1="Kya NexGrab safe hai?", crumb="Safe hai?",
  title="Kya NexGrab Safe Hai? SHA256, Permissions aur Warnings",
  desc="NexGrab ki files khud check karein: SHA256 milane ka tareeqa, har Android permission ki wajah, Windows warning kyun aati hai, aur aap ka data kahan jata hai.",
  sub="Yaqeen na karein, khud check karein.", body="\n".join([
   sec(f"""<h2 id="sha256">SHA256 milayein</h2><p class="lede">Ye har file ka fingerprint hai. Aap ki file ka number neeche wale se bilkul mile to file wohi hai jo hum ne release ki.</p>
<ol class="num"><li>Windows mein Downloads folder kholein, address bar mein <code>cmd</code> likh kar Enter dabayein.</li><li>Ye likhein: <code>certutil -hashfile NexGrab-Windows-Setup.exe SHA256</code></li><li>Jo number aaye usay neeche se milayein.</li></ol>{FILES}"""),
   sec("<h2>Android permissions aur un ki wajah</h2>" + ul([
     ("Internet, network, WiFi", "Video lane aur net ka haal dekhne ke liye"),
     ("Storage (purane Android)", "Android 12 tak file save karne aur kholne ke liye"),
     ("Notification", "Chalti download ki progress dikhane ke liye"),
     ("Foreground service, wake lock", "Phone lock ho tab bhi download chalti rahe"),
     ("Battery ki pabandi hatana", "Aap ki marzi, taake phone download na roke"),
     ("Apps install karna", "Sirf app ke andar Update aur download ki hui APK kholne ke liye")], "cols gap") + '<p class="small gap">Camera, mic, contacts, SMS aur location ki ijazat app nahi mangti.</p>'),
   sec("<div><h2>Jo abhi nahi hai</h2>" + text("""<p>Windows setup par paid code-signing certificate nahi, is liye "Unknown publisher" aata hai. App Play Store par bhi nahi. Ye dono baatein hum chhupate nahi.</p><p>App ka code <a href="https://github.com/Nexgrabapk/nexgrabapk.github.io">GitHub par khula</a> hai aur files wahin banti hain.</p>""")
     + "</div><div><h2>Aap ka data</h2>" + text("""<p>Account connect karna zaroori nahi. Karein to password us site ke apne page par jata hai, NexGrab ke paas nahi.</p><p>Link pehle aap ke device par khulta hai. Wahan video na mile to hamara backup server madad karta hai. Tafseel <a href="privacy.html">Privacy</a> mein.</p>""") + "</div>", "both"),
   GET_BAND("is-nexgrab-safe.html")]),
  faq=[("Antivirus warning de to?", "Pehle SHA256 milayein. Number na mile to file mat chalayein, delete kar ke isi site se dobara lein.")]),

 dict(file="changelog.html", h1="NexGrab mein kya naya hai", crumb="Changelog",
  title="NexGrab Changelog: Har Version mein Kya Naya",
  desc="NexGrab ke naye versions ki tareekh aur tabdeeliyan: Android app, Windows PC app aur Chrome / Edge extension.",
  sub="", faq=[], body=sec('<div class="log">' + "".join(
     f'<section><div><h2>{v}</h2><time datetime="{d}">{dt(d)}</time></div><ul>{"".join(f"<li>{x}</li>" for x in xs)}</ul></section>' for v, d, xs in (
     ("2.2.9 (Windows)", "2026-12-29", ["ZIP naam se aayi video ab asli video file ban jati hai", "YouTube ki madadgar window ab nazar nahi aati"]),
     ("2.2.8", "2026-12-29", ["Har aam video format pehchana jata hai", "Snapchat aur Reddit login ke baghair", "Site ka asal error saaf likha aata hai"]),
     ("2.2.7", "2026-12-28", ["X, Instagram, Telegram aur TikTok par dobara koshish naya link lati hai", "File ke naam mein kharab huroof nahi aate"]),
     ("2.2.5", "2026-12-28", ["Player mein fullscreen aur ghumane ke saaf buttons", "Windows par YouTube ko kam requests"]),
     ("2.2.4", "2026-12-27", ["List ki downloads ek saath chalti hain", "Downloads jaldi shuru hoti hain"]),
     ("2.2.3", "2026-12-26", ["Files apni default app mein khulti hain", "Windows par sahi folder khulta hai", "Android par sharing behtar"]),
     ("2.2.2", "2026-12-24", ["YouTube playlist aur mix"]),
     ("2.2.1 (Windows)", "2026-12-24", ["Har download ki alag window", "Har file ki speed limit", "Speed balancer"]),
     ("2.2.0 (Android)", "2026-12-24", ["App ke andar player", "ZIP / RAR ke andar ki videos", "Nayi downloads gallery mein sab se upar"]),
     ("2.1.3", "2026-12-23", ["Kai links ek saath: paste, Excel aur CSV"]),
     ("2.1.0", "2026-12-23", ["2 GB se bari files theek save hoti hain"]),
     ("2.0.5", "2026-12-23", ["Net toote, phone lock ho ya app band ho, download bachi rehti hai"]),
     ("2.0.0", "2026-12-22", ["App band karne par bhi Android downloads peeche chalti hain"]))) + f'</div><p class="small gap"><a href="{REL.replace("/latest", "")}">Saare versions GitHub par</a></p>') + GET_BAND()),

 dict(file="privacy.html", h1="Privacy aur shartein", crumb="Privacy", title="Privacy Policy and Terms: NexGrab by WSNex",
  desc="NexGrab kaunsa data leta hai aur kaunsa nahi, backup server kab istemal hota hai, connected accounts, Tor, aur istemal ki shartein.", sub="", faq=[], body=sec(text("""
<h2>Privacy</h2><p>NexGrab koi account nahi banata, aur aap ke links ya downloads ka record nahi rakhta. File seedha aap ke device par jati hai.</p>
<p><b>Backup server:</b> app link ko pehle aap ke phone ya PC par hi kholti hai. Wahan se video na mile to link hamare backup server ko bheja jata hai, jo video dhoond kar wapas deta hai.</p>
<p><b>Connected accounts:</b> login us site ke apne page par hota hai. Login aap ke device par rehta hai aur sirf us site ki videos ke liye istemal hota hai.</p>
<p><b>Website:</b> yahan light / dark theme ki pasand aap ke browser mein rehti hai. Naye version ka number GitHub se aata hai.</p>
<h2>Istemal ki shartein</h2><ul><li>Sirf woh content download karein jis ka aap ko haq ya ijazat ho.</li><li>Doosron ka copyright content dobara upload ya bechna mana hai.</li><li>Ghair-qanooni content ke liye NexGrab ka istemal mana hai.</li></ul>
<h2>Copyright shikayat</h2><p><a href="https://github.com/Nexgrabapk/nexgrabapk.github.io/issues">GitHub issues</a> par report karein.</p>
<h2>Trademarks</h2><p>YouTube, Instagram, TikTok, Facebook, X, IDM aur baqi naam apni apni companies ke trademarks hain. NexGrab ka in mein se kisi se koi taluq nahi.</p>"""))),
]

# Purane platform pages: home par bhejo (search / purane links ke liye)
OLD = {"youtube-video-downloader.html": "supported-sites.html#youtube", "instagram-reels-downloader.html": "supported-sites.html#instagram",
       "tiktok-video-downloader.html": "supported-sites.html#tiktok", "facebook-video-downloader.html": "supported-sites.html#facebook",
       "twitter-video-downloader.html": "supported-sites.html#x", "vpn-tor-video-downloader.html": "supported-sites.html#tor",
       "download-app.html": "downloads.html"}

# Search Console / Bing ka code mile to yahan likhein, har page mein lag jayega
GOOGLE_VERIFY = ""
BING_VERIFY = ""


def page(p):
    url = BASE + ("" if p["file"] == "index.html" else p["file"])
    navh = "".join(f'<a href="{f}"{" aria-current=page" if f == p["file"] else ""}>{n}</a>' for f, n in NAV)
    faqh = "".join(f"<details><summary>{html.escape(q)}{ic('chev')}</summary><p>{html.escape(a)}</p></details>" for q, a in p["faq"])
    ld = []
    if p["file"] == "index.html":
        ld.append({"@context": "https://schema.org", "@type": "WebSite", "name": "NexGrab", "url": BASE,
                   "publisher": {"@type": "Organization", "name": "WSNex"}})
    else:
        ld.append({"@context": "https://schema.org", "@type": "BreadcrumbList", "itemListElement": [
            {"@type": "ListItem", "position": 1, "name": "NexGrab", "item": BASE},
            {"@type": "ListItem", "position": 2, "name": p["crumb"], "item": url}]})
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
    verify = (f'<meta name="google-site-verification" content="{GOOGLE_VERIFY}">\n' if GOOGLE_VERIFY else "") + (f'<meta name="msvalidate.01" content="{BING_VERIFY}">\n' if BING_VERIFY else "")
    ax = '\n<link rel="stylesheet" href="assets/astryx.css?v=4">' if 'class="ax' in p["body"] else ""
    lead = f'<h1>{p["h1"]}</h1>{sub}{p.get("lead", "")}'
    if home:
        lead = f'<div class="lead">{lead}</div><div class="peek">{img("pc-main", lazy=False).replace("<img", '<img class="pc"')}{img("android-grab", lazy=False).replace("<img", '<img class="ph"')}</div>'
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
{verify}{THEME_BOOT}
<link rel="preload" href="assets/fonts/onest.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="assets/style.css?v=5">{ax}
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
<footer><div class="wrap"><strong>NexGrab</strong><span>WSNex ki taraf se</span><ul><li><a href="downloads.html">Apps</a></li><li><a href="extension-guide.html">Extension</a></li><li><a href="idm-alternative.html">IDM alternative</a></li><li><a href="supported-sites.html">Sites</a></li><li><a href="is-nexgrab-safe.html">Safe hai?</a></li><li><a href="changelog.html">Changelog</a></li><li><a href="faq.html">FAQ</a></li><li><a href="privacy.html">Privacy</a></li></ul><p>NexGrab koi video store nahi karta. Sirf apna ya ijazat wala content download karein. Sites aur IDM ke naam un ki companies ke trademarks hain, NexGrab ka un se koi taluq nahi.</p></div></footer>
<script src="assets/app.js?v=4" defer></script>
</body>
</html>
"""


def redirect(to):
    page_url = BASE + to.split("#")[0]
    return (f'<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>NexGrab</title>'
            f'<link rel="canonical" href="{page_url}">'
            f'<meta http-equiv="refresh" content="0;url={BASE}{to}"></head><body><a href="{BASE}{to}">NexGrab</a></body></html>')


all_pages = PAGES
for p in all_pages:
    with open(os.path.join(OUT, p["file"]), "w", encoding="utf-8") as f:
        f.write(page(p))
for f, to in OLD.items():
    with open(os.path.join(OUT, f), "w", encoding="utf-8") as fh:
        fh.write(redirect(to))
with open(os.path.join(OUT, "sitemap.xml"), "w") as f:
    f.write('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" '
            'xmlns:image="http://www.google.com/schemas/sitemap-image/1.1">\n')
    for p in all_pages:
        u = BASE + ("" if p["file"] == "index.html" else p["file"])
        pr = "1.0" if p["file"] == "index.html" else ("0.3" if p["file"] == "privacy.html" else "0.7")
        imgs = ""
        if p["file"] in ("index.html", "downloads.html"):
            imgs = "".join(f"<image:image><image:loc>{BASE}assets/shots/{k}.webp</image:loc></image:image>" for k in ('android-grab', 'android-downloads', 'pc-main', 'pc-dialog'))
        f.write(f"  <url><loc>{u}</loc><lastmod>{TODAY}</lastmod><priority>{pr}</priority>{imgs}</url>\n")
    f.write("</urlset>\n")
open(os.path.join(OUT, "robots.txt"), "w").write(f"User-agent: *\nAllow: /\n\nSitemap: {BASE}sitemap.xml\n")
json.dump({"name": "NexGrab - Video Downloader", "short_name": "NexGrab", "start_url": "./", "display": "standalone",
           "background_color": "#0f1115", "theme_color": "#0f1115",
           "icons": [{"src": "assets/logo-192.png", "sizes": "192x192", "type": "image/png"},
                     {"src": "assets/logo-512.png", "sizes": "512x512", "type": "image/png"}]},
          open(os.path.join(OUT, "manifest.webmanifest"), "w"), indent=1)
open(os.path.join(OUT, ".nojekyll"), "w").write("")
nf = dict(file="404.html", h1="Ye page nahi mila", crumb="404", title="Page nahi mila: NexGrab", desc="Ye page nahi mila.", sub="Shayad link purana hai. Yahan se aage chalein.",
          faq=[], body=GET_BAND())
open(os.path.join(OUT, "404.html"), "w", encoding="utf-8").write(
    page(nf).replace('content="index,follow,max-image-preview:large"', 'content="noindex"').replace('<meta charset="utf-8">', '<meta charset="utf-8">\n<base href="/">', 1))
print("pages:", len(all_pages), "redirects:", len(OLD))

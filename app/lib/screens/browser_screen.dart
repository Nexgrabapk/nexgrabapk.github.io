import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/api.dart';
import '../services/bg.dart';
import '../services/downloads.dart';
import '../services/tor.dart';
import '../theme.dart';
import '../widgets/nx_thumb.dart';

/// Page par mili hui ek video / image.
class PageMedia {
  final String type; // video, image, page
  final String url;
  final String name;
  final String thumb;
  PageMedia(this.type, this.url, this.name, [this.thumb = '']);
}

class _Tab {
  final int id;
  final WebViewController c;
  String url = '';
  String title = 'Naya tab';
  double progress = 0;
  List<PageMedia> media = [];
  _Tab(this.id, this.c);
}

/// Page ki saari videos / images naam ke saath nikaalne wala script.
const _scanJs = r'''
(function(){
  function abs(u){try{return new URL(u, location.href).href}catch(e){return ''}}
  function txt(s){return (s||'').replace(/\s+/g,' ').trim().slice(0,120)}
  function near(el){
    var n=el, k=0;
    while(n && k<6){
      var a=n.getAttribute && (n.getAttribute('aria-label')||n.getAttribute('title')||n.getAttribute('data-title'));
      if(a && txt(a).length>2) return txt(a);
      var h=n.querySelector && n.querySelector('h1,h2,h3,figcaption,.title,[class*="title"]');
      if(h && txt(h.textContent).length>2) return txt(h.textContent);
      n=n.parentElement; k++;
    }
    return '';
  }
  var out=[], seen={};
  function add(type,u,name,thumb){u=abs(u); if(!/^https?:/.test(u)||seen[u]) return; seen[u]=1; out.push({type:type,url:u,name:txt(name),thumb:thumb?abs(thumb):''});}
  var vext=/\.(mp4|m4v|webm|mkv|mov|avi|3gp|3g2|flv|f4v|wmv|asf|mpg|mpeg|ogv|vob|divx|rmvb|ts|m2ts|mts|m3u8|mpd|mp3|m4a)(\?|#|$)/i;
  document.querySelectorAll('video').forEach(function(v,i){
    var s=v.currentSrc||v.src; if(!s){var so=v.querySelector('source'); if(so) s=so.src;}
    if(s && !/^blob:/.test(s)) add('video', s, near(v)||document.title+' '+(i+1), v.poster);
    v.querySelectorAll('source').forEach(function(so){ if(so.src && !/^blob:/.test(so.src)) add('video', so.src, near(v)||document.title, v.poster); });
  });
  document.querySelectorAll('a[href]').forEach(function(a){ if(vext.test(a.href)) add('video', a.href, txt(a.textContent)||a.getAttribute('download')||'', ''); });
  ['og:video','og:video:url','og:video:secure_url','twitter:player:stream'].forEach(function(p){
    var m=document.querySelector('meta[property="'+p+'"],meta[name="'+p+'"]'); if(m && m.content && vext.test(m.content)) add('video', m.content, document.title, '');
  });
  document.querySelectorAll('img').forEach(function(im){
    var s=im.currentSrc||im.src; if(!s || /^data:/.test(s)) return;
    if((im.naturalWidth||0)<200 || (im.naturalHeight||0)<150) return;
    add('image', s, im.alt||im.title||near(im), s);
  });
  return JSON.stringify(out.slice(0,200));
})();
''';

/// Lamba dabane par image / video download.
const _holdJs = r'''
(function(){ if(window.__nxh) return; window.__nxh=1; var t=null, sx=0, sy=0;
function pick(el){
  var media=null, link=null;
  for(var k=0; el && k<8; k++, el=el.parentElement){
    if(!media && el.tagName==='IMG') media={type:'image',url:el.currentSrc||el.src,name:el.alt||el.title||''};
    if(!media && el.tagName==='VIDEO'){var s=el.currentSrc||el.src||((el.querySelector('source')||{}).src); media={type:'video',url:s,name:el.title||document.title, poster:el.poster||''};}
    if(!link && el.tagName==='A' && el.href && /^https?:/.test(el.href)) link={url:el.href,name:(el.innerText||el.title||'').trim().slice(0,100)};
  }
  if(media && (!media.url || /^(blob|data):/.test(media.url))) media=null;
  return (media||link)?{media:media,link:link}:null;
}
var O={passive:true,capture:true}, last=0;
function send(p){ var n=Date.now(); if(n-last<1200) return; last=n; try{NexGrab.postMessage(JSON.stringify(p));}catch(x){} }
// Android WebView ~0.5s par khud long-press shuru karta hai aur "touchcancel" bhejta hai - is liye
// asal long-press ka signal (contextmenu) bhi pakdo, aur touchcancel par timer mat roko
window.addEventListener('touchstart',function(e){clearTimeout(t); var p=pick(e.target); if(!p) return;
  var tc=e.touches&&e.touches[0]; sx=tc?tc.clientX:0; sy=tc?tc.clientY:0;
  t=setTimeout(function(){ send(p); },550);},O);
window.addEventListener('touchmove',function(e){var tc=e.touches&&e.touches[0]; if(tc && (Math.abs(tc.clientX-sx)>12||Math.abs(tc.clientY-sy)>12)) clearTimeout(t);},O);
['touchend','scroll'].forEach(function(n){window.addEventListener(n,function(){clearTimeout(t)},O);});
window.addEventListener('contextmenu',function(e){ var p=pick(e.target); if(p){ e.preventDefault(); clearTimeout(t); send(p); } },{capture:true});
})();
''';

/// NexGrab Browser: tabs, Tor, aur page ki har video naam ke saath download list.
class BrowserScreen extends StatefulWidget {
  final void Function(String url) onGrab;
  const BrowserScreen({super.key, required this.onGrab});

  @override
  State<BrowserScreen> createState() => BrowserScreenState();
}

class BrowserScreenState extends State<BrowserScreen> {
  static const normalHome = 'https://www.google.com';
  // Tor Browser ka home: DuckDuckGo ka .onion (privacy search)
  static const torHome = 'https://duckduckgogg42xjoc72x3sjasowoarfbgcmvfimaftt6twagswzczad.onion/';
  String get home => _torMode ? torHome : normalHome;

  /// Tor Browser mode: alag tabs, sab Tor se, band karne par history/cookies saaf.
  bool _torMode = false;
  // Tor tabs mein khuli sites - Tor band par sirf inki cookies saaf (accounts ki nahi)
  final Set<String> _torHosts = {};
  static final _keep = RegExp(r'(^|\.)(instagram\.com|facebook\.com|fbcdn\.net|threads\.net|x\.com|twitter\.com|google\.com|youtube\.com|googleusercontent\.com)$');

  void _noteTorHost(String u) {
    final h = Uri.tryParse(u)?.host ?? '';
    if (h.isNotEmpty && !_keep.hasMatch(h)) _torHosts.add(h);
  }
  List<_Tab> _tabs = [];
  int _cur = 0;
  List<_Tab> _otherTabs = [];
  int _otherCur = 0;
  int _nextId = 1;
  final _addr = TextEditingController();
  final _focus = FocusNode();
  bool _torBusy = false;
  bool _canBack = false, _canFwd = false;

  bool get _ok => Platform.isAndroid;
  _Tab? get _tab => _tabs.isEmpty ? null : _tabs[_cur];

  @override
  void initState() {
    super.initState();
    if (!_ok) return;
    // Site ka koi bhi download (zip / iso / exe, bina naam wale link bhi) -> NexGrab
    Bg.onWebDownload = (m) {
      final url = (m['url'] ?? '').toString();
      if (!url.startsWith('http')) return;
      final ua = (m['ua'] ?? '').toString(), ck = (m['cookie'] ?? '').toString(), ref = (m['referer'] ?? '').toString();
      Downloads.extraHeaders[url] = {
        if (ua.isNotEmpty) 'User-Agent': ua,
        if (ck.isNotEmpty) 'Cookie': ck,
        if (ref.startsWith('http')) 'Referer': ref,
      };
      if (mounted) _confirm(PageMedia('file', url, (m['name'] ?? '').toString()));
    };
    _newTab(home);
    Tor.I.addListener(_onTor);
  }

  void _onTor() {
    if (!mounted) return;
    if (Tor.I.webProxy != _torMode) _switchMode(Tor.I.webProxy);
    setState(() {});
  }

  /// Normal <-> Tor Browser
  Future<void> _switchMode(bool tor) async {
    if (tor == _torMode) return;
    final leaving = _tabs;
    final t = _otherTabs, c = _otherCur;
    _otherTabs = leaving;
    _otherCur = _cur;
    _tabs = t;
    _cur = c;
    _torMode = tor;
    if (!tor) {
      // Tor Browser band: uske tabs, cookies, cache sab saaf (Tor Browser jaisa)
      for (final tab in _otherTabs) {
        try {
          await tab.c.clearCache();
          await tab.c.clearLocalStorage();
        } catch (_) {}
      }
      _otherTabs = [];
      _otherCur = 0;
      // Pehle yahan app ki SAARI cookies mitti thin -> Instagram/FB/X/YouTube accounts disconnect ho jate the
      for (final h in _torHosts) {
        await Bg.clearCookies('https://$h/');
      }
      _torHosts.clear();
    }
    if (_tabs.isEmpty) _newTab(home);
    if (_cur >= _tabs.length) _cur = _tabs.length - 1;
    if (mounted) setState(() {});
    _sync(_tabs[_cur]);
  }

  _Tab _newTab(String url) {
    late _Tab tab;
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(NX.bg)
      // Asli Chrome jaisa (WebView wala "wv" nahi) - Instagram/Google login rokte nahi
      ..setUserAgent(_ua)
      ..addJavaScriptChannel('NexGrab', onMessageReceived: (m) {
        try {
          final j = jsonDecode(m.message) as Map;
          _holdMenu(j['media'] is Map ? j['media'] as Map : null, j['link'] is Map ? j['link'] as Map : null);
        } catch (_) {}
      });
    tab = _Tab(_nextId++, c);
    c.setNavigationDelegate(NavigationDelegate(
      onProgress: (p) {
        tab.progress = p / 100;
        if (p >= 40) c.runJavaScript(_holdJs).catchError((_) {});
        if (tab == _tab && mounted) setState(() {});
      },
      onPageStarted: (u) {
        tab.url = u;
        tab.media = [];
        _sync(tab);
      },
      onPageFinished: (u) async {
        tab.url = u;
        tab.progress = 1;
        if (_torMode) _noteTorHost(u);
        Bg.hookDownloads();
        try {
          tab.title = (await c.getTitle()) ?? u;
          await c.runJavaScript(_holdJs);
        } catch (_) {}
        await _scan(tab);
        _sync(tab);
      },
      onUrlChange: (ch) {
        if (ch.url != null) {
          tab.url = ch.url!;
          if (_torMode) _noteTorHost(ch.url!);
          // Single-page sites (YouTube, Instagram): naye video par dobara scan
          c.runJavaScript(_holdJs).catchError((_) {});
          Future.delayed(const Duration(milliseconds: 1500), () => _scan(tab).then((_) => _sync(tab)));
          _sync(tab);
        }
      },
      onNavigationRequest: (r) {
        if (Api.isDirect(r.url)) {
          _confirm(PageMedia('video', r.url, ''));
          return NavigationDecision.prevent;
        }
        return NavigationDecision.navigate;
      },
    ));
    c.loadRequest(Uri.parse(url));
    _tabs.add(tab);
    _cur = _tabs.length - 1;
    _sync(tab);
    return tab;
  }

  Future<void> _scan(_Tab tab) async {
    try {
      var r = await tab.c.runJavaScriptReturningResult(_scanJs);
      dynamic v = r;
      if (v is String) {
        v = jsonDecode(v);
        if (v is String) v = jsonDecode(v);
      }
      if (v is List) {
        tab.media = v
            .whereType<Map>()
            .map((m) => PageMedia(m['type'].toString(), m['url'].toString(), (m['name'] ?? '').toString(),
                (m['thumb'] ?? '').toString()))
            .toList();
      }
    } catch (_) {}
  }

  void _sync(_Tab tab) async {
    if (tab != _tab || !mounted) return;
    if (!_focus.hasFocus) _addr.text = tab.url;
    try {
      _canBack = await tab.c.canGoBack();
      _canFwd = await tab.c.canGoForward();
    } catch (_) {}
    if (mounted) setState(() {});
  }

  /// Bahar se URL kholna.
  void open(String text) => _go(text);

  void _go(String text) {
    var t = text.trim();
    final tab = _tab;
    if (t.isEmpty || tab == null) return;
    final looksUrl = !t.contains(' ') && (t.contains('.') || t.startsWith('http'));
    if (!looksUrl) {
      t = '${_torMode ? torHome : 'https://duckduckgo.com/'}?q=${Uri.encodeQueryComponent(t)}';
    } else if (!t.startsWith('http://') && !t.startsWith('https://')) {
      t = (t.contains('.onion') ? 'http://' : 'https://') + t;
    }
    _focus.unfocus();
    if (Api.isOnion(t) && !Tor.I.webProxy) {
      _toast('.onion site ke liye Tor on ho raha hai...');
      _toggleTor().then((_) {
        if (Tor.I.webProxy) tab.c.loadRequest(Uri.parse(t));
      });
      return;
    }
    tab.c.loadRequest(Uri.parse(t));
  }

  Future<void> _toggleTor() async {
    if (_torBusy) return;
    setState(() => _torBusy = true);
    try {
      if (Tor.I.webProxy) {
        await Tor.I.setWebProxy(false);
        await _switchMode(false);
        _toast('Tor Browser band - history aur cookies saaf. Normal browser wapas.');
      } else {
        _toast('Tor Browser khul raha hai... (pehli dafa 30-60 second)');
        final ok = await Tor.I.ensure();
        if (!ok) {
          _toast('Tor start nahi ho saka, dobara try karein');
        } else if (await Tor.I.setWebProxy(true)) {
          await _switchMode(true);
          _toast('🧅 Tor Browser on - sab traffic Tor se, private');
        } else {
          _toast('Is phone ka WebView Tor proxy support nahi karta. Play Store se "Android System WebView" aur "Chrome" update karein.');
        }
      }
    } finally {
      if (mounted) setState(() => _torBusy = false);
    }
  }

  static const _ua = 'Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) '
          'Chrome/131.0.0.0 Mobile Safari/537.36';

  Future<void> _download(PageMedia m) async {
    if (m.type == 'page') {
      widget.onGrab(m.url);
      return;
    }
    // File server ko wohi pehchan do jo is browser ki hai (cookies + page), warna wo connection kaat deta hai.
    // Social sites ke account ki cookies kabhi nahi.
    if (Downloads.extraHeaders[m.url] == null) {
      final ref = _tab?.url ?? '';
      final ck = Api.noTor(m.url) ? '' : await Bg.cookies(m.url);
      Downloads.extraHeaders[m.url] = {
        'User-Agent': _ua,
        if (ck.isNotEmpty) 'Cookie': ck,
        if (ref.startsWith('http')) 'Referer': ref,
      };
    }
    final info = Api.directInfo(m.url,
        name: m.name.isEmpty ? null : m.name,
        thumbnail: m.thumb,
        platform: m.type == 'image' ? 'Image' : (m.type == 'file' ? 'File' : 'Video'));
    Downloads.I.start(info, info.qualities.first);
  }

  void _confirm(PageMedia m) {
    final name = _displayName(m);
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: NX.card,
        title: Text(m.type == 'image' ? 'Image download karein?' : 'Download karein?'),
        content: Text(name, maxLines: 3, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Nahi')),
          FilledButton(
            onPressed: () {
              Navigator.pop(c);
              _download(m);
              _toast('Download shuru: $name');
            },
            child: const Text('Download'),
          ),
        ],
      ),
    );
  }

  /// Lamba dabane par menu: naya tab / download / copy (Chrome jaisa)
  void _holdMenu(Map? media, Map? link) {
    final linkUrl = link?['url']?.toString();
    final mUrl = media?['url']?.toString();
    final isImg = media?['type'] == 'image';
    showModalBottomSheet(
      context: context,
      backgroundColor: NX.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(linkUrl ?? mUrl ?? '', maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: NX.muted, fontSize: 12)),
            ),
            if (linkUrl != null)
              ListTile(
                dense: true,
                leading: Icon(Icons.download_rounded, color: NX.cyan),
                title: Text(isImg ? 'Is video ko download karo' : 'Link ki video download karo',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: isImg ? const Text('Tasveer ke peeche wali video (qualities ke saath)') : null,
                onTap: () {
                  Navigator.pop(c);
                  if (Api.isDirect(linkUrl)) {
                    _download(PageMedia('video', linkUrl, (link?['name'] ?? '').toString()));
                  } else {
                    widget.onGrab(linkUrl);
                  }
                },
              ),
            if (linkUrl != null)
              ListTile(
                dense: true,
                leading: Icon(Icons.tab_rounded, color: NX.cyan),
                title: const Text('Naye tab mein kholo'),
                onTap: () {
                  Navigator.pop(c);
                  setState(() => _newTab(linkUrl));
                  _toast('Naya tab khula (${_tabs.length} tabs)');
                },
              ),
            if (mUrl != null)
              ListTile(
                dense: true,
                leading: Icon(isImg ? Icons.image_rounded : Icons.movie_rounded, color: NX.green),
                title: Text(isImg ? (linkUrl != null ? 'Sirf tasveer (thumbnail) save karo' : 'Image download karo') : 'Yeh video download karo'),
                onTap: () {
                  Navigator.pop(c);
                  _download(PageMedia(isImg ? 'image' : 'video', mUrl, (media?['name'] ?? '').toString(),
                      isImg ? mUrl : (media?['poster'] ?? '').toString()));
                  _toast('Download shuru - Downloads tab dekhein');
                },
              ),
            if (mUrl != null)
              ListTile(
                dense: true,
                leading: const Icon(Icons.open_in_new_rounded),
                title: Text(isImg ? 'Image naye tab mein' : 'Video naye tab mein'),
                onTap: () {
                  Navigator.pop(c);
                  setState(() => _newTab(mUrl));
                },
              ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Link copy karo'),
              onTap: () {
                Navigator.pop(c);
                Clipboard.setData(ClipboardData(text: linkUrl ?? mUrl ?? ''));
                _toast('Link copy ho gaya');
              },
            ),
          ],
        ),
      ),
    );
  }

  String _displayName(PageMedia m) {
    if (m.name.isNotEmpty) return m.name;
    final segs = Uri.tryParse(m.url)?.pathSegments ?? const [];
    try {
      return segs.isNotEmpty && segs.last.isNotEmpty ? Uri.decodeComponent(segs.last) : m.url;
    } catch (_) {
      return m.url;
    }
  }

  /// Page ki saari videos / images ki list - naam ke saath, chun kar download.
  Future<void> _showMedia() async {
    final tab = _tab;
    if (tab == null) return;
    await _scan(tab);
    if (!mounted) return;
    final page = PageMedia('page', tab.url, tab.title.isEmpty ? tab.url : tab.title);
    final videos = tab.media.where((m) => m.type == 'video').toList();
    final images = tab.media.where((m) => m.type == 'image').toList();
    final sel = <PageMedia>{};
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: NX.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          Widget row(PageMedia m, {bool pick = true}) {
            final name = _displayName(m);
            final isSel = sel.contains(m);
            return ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  width: 54,
                  height: 36,
                  child: m.thumb.isNotEmpty
                      ? NxThumb(m.thumb, icon: m.type == 'image' ? Icons.image_rounded : Icons.movie_rounded)
                      : _ph(m),
                ),
              ),
              title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
              subtitle: Text(
                m.type == 'page' ? 'NexGrab server se (quality chun sakte hain)' : Uri.tryParse(m.url)?.host ?? '',
                maxLines: 1,
                style: TextStyle(fontSize: 11, color: NX.muted),
              ),
              trailing: pick
                  ? Checkbox(value: isSel, onChanged: (_) => set(() => isSel ? sel.remove(m) : sel.add(m)))
                  : IconButton(
                      icon: Icon(Icons.download_rounded, color: NX.cyan),
                      onPressed: () {
                        Navigator.pop(c);
                        _download(m);
                      },
                    ),
              onTap: pick ? () => set(() => isSel ? sel.remove(m) : sel.add(m)) : null,
            );
          }

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                    child: Text('Is page par: ${videos.length} video, ${images.length} image',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        row(page, pick: false),
                        if (videos.isNotEmpty) _head('🎬 Videos'),
                        ...videos.map(row),
                        if (images.isNotEmpty) _head('🖼 Images'),
                        ...images.map(row),
                        if (videos.isEmpty && images.isEmpty)
                          Padding(
                            padding: EdgeInsets.all(14),
                            child: Text(
                                'Is page par seedhi video file nahi mili. Upar wala "NexGrab server se" button YouTube, Instagram, TikTok waghera ke liye kaam karta hai.',
                                style: TextStyle(color: NX.muted, fontSize: 12.5)),
                          ),
                      ],
                    ),
                  ),
                  if (videos.isNotEmpty || images.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                      child: Row(
                        children: [
                          TextButton(
                            onPressed: () => set(() {
                              if (sel.length == videos.length + images.length) {
                                sel.clear();
                              } else {
                                sel
                                  ..addAll(videos)
                                  ..addAll(images);
                              }
                            }),
                            child: const Text('Sab chuno'),
                          ),
                          const Spacer(),
                          FilledButton.icon(
                            onPressed: sel.isEmpty
                                ? null
                                : () {
                                    Navigator.pop(c);
                                    for (final m in sel) {
                                      _download(m);
                                    }
                                    _toast('${sel.length} download shuru - Downloads tab dekhein');
                                  },
                            icon: const Icon(Icons.download_rounded),
                            label: Text('Download (${sel.length})'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 2),
        child: Text(t, style: TextStyle(color: NX.muted, fontSize: 12, fontWeight: FontWeight.w600)),
      );

  Widget _ph(PageMedia m) => Container(
        color: NX.card2,
        child: Icon(m.type == 'image' ? Icons.image_rounded : Icons.movie_rounded, size: 18, color: NX.muted),
      );

  void _showTabs() {
    showModalBottomSheet(
      context: context,
      backgroundColor: NX.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.add_rounded, color: NX.cyan),
                title: const Text('Naya tab'),
                onTap: () {
                  Navigator.pop(c);
                  setState(() => _newTab(home));
                },
              ),
              Divider(height: 1, color: NX.line),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (var i = 0; i < _tabs.length; i++)
                      ListTile(
                        dense: true,
                        selected: i == _cur,
                        selectedTileColor: NX.cyan.withValues(alpha: 0.08),
                        leading: Text('${i + 1}', style: TextStyle(color: NX.muted)),
                        title: Text(_tabs[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(_tabs[i].url, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: NX.muted)),
                        trailing: IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            setState(() {
                              _tabs.removeAt(i);
                              if (_tabs.isEmpty) _newTab(home);
                              if (_cur >= _tabs.length) _cur = _tabs.length - 1;
                            });
                            set(() {});
                            _sync(_tabs[_cur]);
                          },
                        ),
                        onTap: () {
                          Navigator.pop(c);
                          setState(() => _cur = i);
                          _sync(_tabs[i]);
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 3)));
  }

  /// Back button: pehle browser mein peeche.
  Future<bool> goBack() async {
    final tab = _tab;
    if (tab != null && await tab.c.canGoBack()) {
      await tab.c.goBack();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    Bg.onWebDownload = null;
    if (_ok) Tor.I.removeListener(_onTor);
    _addr.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tab = _tab;
    if (!_ok || tab == null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('NexGrab Browser abhi sirf Android app mein hai.\nPC par apna browser + NexGrab extension use karein.',
              textAlign: TextAlign.center, style: TextStyle(color: NX.muted)),
        ),
      );
    }
    final n = tab.media.length;
    return Column(
      children: [
        if (_torMode)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            color: NX.violet.withValues(alpha: 0.25),
            child: Row(
              children: [
                const Text('🧅', style: TextStyle(fontSize: 14)),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text('Tor Browser - private (band karne par sab saaf)',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ),
                InkWell(
                  onTap: _torBusy ? null : _toggleTor,
                  child: Padding(
                    padding: EdgeInsets.all(2),
                    child: Text('Band karo', style: TextStyle(fontSize: 12, color: NX.cyan)),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
          child: Row(
            children: [
              _icon(Icons.arrow_back_rounded, _canBack ? () => tab.c.goBack() : null),
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: TextField(
                    controller: _addr,
                    focusNode: _focus,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    onSubmitted: _go,
                    onTap: () => _addr.selection = TextSelection(baseOffset: 0, extentOffset: _addr.text.length),
                    style: const TextStyle(fontSize: 13.5),
                    decoration: InputDecoration(
                      hintText: _torMode ? 'Tor search ya .onion likhein' : 'Search ya website likhein',
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      prefixIcon: Icon(
                        Tor.I.webProxy ? Icons.security_rounded : Icons.public_rounded,
                        size: 18,
                        color: Tor.I.webProxy ? NX.violet : NX.muted,
                      ),
                      prefixIconConstraints: const BoxConstraints(minWidth: 34),
                    ),
                  ),
                ),
              ),
              AnimatedBuilder(
                animation: Tor.I,
                builder: (context, child) => IconButton(
                  tooltip: 'Tor',
                  visualDensity: VisualDensity.compact,
                  onPressed: _torBusy ? null : _toggleTor,
                  icon: _torBusy || Tor.I.isStarting
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, value: Tor.I.progress > 0 ? Tor.I.progress / 100 : null))
                      : Opacity(opacity: Tor.I.webProxy ? 1 : 0.4, child: const Text('🧅', style: TextStyle(fontSize: 20))),
                ),
              ),
              InkWell(
                onTap: _showTabs,
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border.all(color: NX.text, width: 1.6),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text('${_tabs.length}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded, size: 22),
                color: NX.card2,
                onSelected: (v) {
                  if (v == 'fwd') tab.c.goForward();
                  if (v == 'reload') tab.c.reload();
                  if (v == 'new') setState(() => _newTab(home));
                  if (v == 'home') tab.c.loadRequest(Uri.parse(home));
                },
                itemBuilder: (_) => [
                  if (_canFwd) const PopupMenuItem(value: 'fwd', child: Text('Aage ➜')),
                  const PopupMenuItem(value: 'reload', child: Text('Reload')),
                  const PopupMenuItem(value: 'new', child: Text('Naya tab')),
                  const PopupMenuItem(value: 'home', child: Text('Home')),
                ],
              ),
            ],
          ),
        ),
        if (tab.progress < 1) LinearProgressIndicator(value: tab.progress, minHeight: 2),
        Expanded(
          child: Stack(
            children: [
              KeyedSubtree(key: ValueKey(tab.id), child: WebViewWidget(controller: tab.c)),
              Positioned(
                right: 12,
                bottom: 12,
                child: FloatingActionButton.extended(
                  heroTag: 'grab',
                  backgroundColor: NX.cyan,
                  foregroundColor: NX.onAccent,
                  onPressed: _showMedia,
                  icon: const Icon(Icons.download_rounded),
                  label: Text(n > 0 ? 'Download ($n)' : 'Download',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _icon(IconData i, VoidCallback? f) => IconButton(
        visualDensity: VisualDensity.compact,
        onPressed: f,
        icon: Icon(i, size: 22, color: f == null ? NX.muted.withValues(alpha: 0.4) : NX.text),
      );
}

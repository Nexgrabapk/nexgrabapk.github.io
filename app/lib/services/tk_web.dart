import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:webview_flutter/webview_flutter.dart';

import 'api.dart';
import 'bg.dart';
import 'downloads.dart';
import 'local_extract.dart';

/// TikTok bina login: app ke andar chhupa browser (WebView) TikTok ka page kholta hai, bilkul Chrome ki tarah.
/// TikTok aam program (yt-dlp phone par) ko "login karo" page par bhej deta hai, asli browser ko nahi.
/// Koi account istemal nahi hota: sirf TikTok ki aam (guest) cookies jo har visitor ko milti hain.
class TkWeb {
  TkWeb._();

  static const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/131.0.0.0 Safari/537.36';

  // Login wali cookies kabhi download ke saath nahi jati
  static final _authCookie = RegExp(r'^(sessionid|sessionid_ss|sid_tt|sid_guard|uid_tt|uid_tt_ss|sid_ucp_v1|ssid_ucp_v1|passport_.*|cmpl_token|multi_sids|odin_tt)$');

  static bool isTikTok(String u) {
    final h = (Uri.tryParse(u)?.host ?? '').toLowerCase();
    return h == 'tiktok.com' || h.endsWith('.tiktok.com');
  }

  // Page ke andar se sirf zaroori cheezein (poora JSON bahut bara hota hai)
  static const _js = r'''
(function(){
  try{
    var el=document.getElementById('__UNIVERSAL_DATA_FOR_REHYDRATION__');
    if(!el) return '';
    var d=JSON.parse(el.textContent||'{}'), s=(d.__DEFAULT_SCOPE__||{})['webapp.video-detail'];
    if(!s) return '';
    var it=(s.itemInfo||{}).itemStruct||{}, v=it.video||{}, m=it.music||{}, a=it.author||{};
    var list=[];
    (v.bitrateInfo||[]).forEach(function(b){
      var u=((b.PlayAddr||{}).UrlList||[])[0];
      if(u) list.push({u:u,h:Math.min((b.PlayAddr||{}).Height||0,(b.PlayAddr||{}).Width||0)||0,br:b.Bitrate||0,c:b.CodecType||''});
    });
    var imgs=[];
    ((it.imagePost||{}).images||[]).forEach(function(i){var u=((i.imageURL||{}).urlList||[])[0]; if(u) imgs.push(u);});
    return JSON.stringify({st:s.statusCode||0,id:it.id||'',desc:it.desc||'',cover:v.cover||v.originCover||'',
      dur:v.duration||0,user:a.nickname||a.uniqueId||'',play:v.playAddr||'',dl:v.downloadAddr||'',
      h:Math.min(v.height||0,v.width||0)||0,list:list,imgs:imgs,music:m.playUrl||''});
  }catch(e){return ''}
})()''';

  /// TikTok video / photo post ki maloomat. Android ke ilawa ya na mile to null.
  static Future<VideoInfo?> info(String url) async {
    if (!Platform.isAndroid) return null;
    final ready = Completer<void>();
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(ua)
      ..setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
        if (!ready.isCompleted) ready.complete();
      }));
    await c.loadRequest(Uri.parse(url));
    await ready.future.timeout(const Duration(seconds: 25), onTimeout: () {});
    // TikTok pehle apna chhota check (JS) chalata hai phir page dobara aata hai: thora intezar
    Map? d;
    for (var i = 0; i < 20 && d == null; i++) {
      try {
        var r = (await c.runJavaScriptReturningResult(_js)).toString();
        // Android WebView string ko quotes mein lapet kar deta hai
        if (r.startsWith('"')) r = jsonDecode(r) as String;
        if (r.isNotEmpty && r != 'null') d = jsonDecode(r) as Map;
      } catch (_) {}
      if (d == null) await Future.delayed(const Duration(milliseconds: 1000));
    }
    try {
      await c.loadRequest(Uri.parse('about:blank'));
    } catch (_) {}
    if (d == null) return null;
    final st = d['st'] is int ? d['st'] as int : 0;
    if (st == 10216 || st == 10222) {
      throw ApiException('Yeh TikTok post private hai (sirf followers dekh sakte hain). Public video bina login aati hai.');
    }

    // Guest cookies (login wali nahi) download ke liye
    final raw = await Bg.cookies('https://www.tiktok.com/');
    final cookie = raw
        .split(';')
        .map((e) => e.trim())
        .where((e) => e.contains('=') && !_authCookie.hasMatch(e.substring(0, e.indexOf('='))))
        .join('; ');
    void reg(String u) => Downloads.extraHeaders[u] = {
          if (cookie.isNotEmpty) 'Cookie': cookie,
          'User-Agent': ua,
          'Referer': 'https://www.tiktok.com/',
        };

    final qs = <Quality>[];
    final seen = <String>{};
    final list = (d['list'] as List? ?? []).whereType<Map>().toList()
      ..sort((a, b) => ((b['br'] ?? 0) as num).compareTo((a['br'] ?? 0) as num));
    // H.264 pehle (har phone / WhatsApp par chalti), phir baqi
    list.sort((a, b) => ('${a['c']}'.contains('h264') ? 0 : 1).compareTo('${b['c']}'.contains('h264') ? 0 : 1));
    for (final b in list) {
      final u = '${b['u']}';
      final h = (b['h'] ?? 0) as num;
      final label = '${h > 0 ? '${h}p' : 'Video'}${'${b['c']}'.contains('h264') ? '' : ' (HEVC)'}';
      if (!seen.add(label) || !seen.add(u)) continue;
      reg(u);
      qs.add(Quality('${LocalExtract.directPrefix}mp4|$u', label));
    }
    for (final k in ['play', 'dl']) {
      final u = '${d[k] ?? ''}';
      if (u.startsWith('http') && qs.isEmpty) {
        reg(u);
        final h = (d['h'] ?? 0) as num;
        qs.add(Quality('${LocalExtract.directPrefix}mp4|$u', h > 0 ? '${h}p' : 'Video'));
      }
    }
    var n = 0;
    for (final u in (d['imgs'] as List? ?? []).map((e) => '$e')) {
      if (!u.startsWith('http')) continue;
      reg(u);
      qs.add(Quality('${LocalExtract.directPrefix}jpg|$u', 'Photo ${++n}'));
    }
    final music = '${d['music'] ?? ''}';
    if (music.startsWith('http')) {
      reg(music);
      qs.add(Quality('${LocalExtract.directPrefix}mp3|$music', 'MP3 Audio'));
    }
    if (qs.isEmpty) return null;
    var title = '${d['desc'] ?? ''}'.trim();
    if (title.length > 80) title = title.substring(0, 80);
    final dur = (d['dur'] ?? 0) as num;
    return VideoInfo(
      url: url,
      title: title.isEmpty ? 'TikTok ${d['id']}' : title,
      thumbnail: '${d['cover'] ?? ''}',
      uploader: '${d['user'] ?? ''}',
      duration: dur > 0 ? '${dur ~/ 60}:${(dur % 60).toInt().toString().padLeft(2, '0')}' : '',
      platform: 'TikTok',
      qualities: qs,
    );
  }
}

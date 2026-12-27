import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:webview_flutter/webview_flutter.dart';

import 'api.dart';
import 'local_extract.dart';
import 'tk_web.dart';
import 'ytdlp.dart';

/// Universal: page ko chhupe browser mein khol kar dekho ke wo kaunsi video chalata hai (m3u8 / mp4).
/// Jab yt-dlp ka us site wala hissa toot jaye aur page ke code mein bhi link na ho. Tor on ho to ye bhi Tor se.
class PageWeb {
  PageWeb._();

  static const _js = r'''
(function(){
  try{
    var o=[];
    document.querySelectorAll('video').forEach(function(v){
      if((v.currentSrc||'').indexOf('http')==0) o.push(v.currentSrc);
      try{ v.muted=true; var p=v.play(); if(p&&p.catch) p.catch(function(){}); }catch(e){}
    });
    document.querySelectorAll('video source,link[as=fetch],link[as=video]').forEach(function(s){ o.push(s.src||s.href||''); });
    performance.getEntriesByType('resource').forEach(function(r){ o.push(r.name); });
    o=o.filter(function(u){ return /^https?:.*\.(m3u8|mp4)(\?|#|$)/i.test(u); });
    var m=document.querySelector('meta[property="og:title"]'), i=document.querySelector('meta[property="og:image"]');
    return JSON.stringify({u:o.slice(0,60),t:(m&&m.content)||document.title||'',i:(i&&i.content)||''});
  }catch(e){return ''}
})()''';

  static final _bad = RegExp(r'preview|trailer|thumb|sprite|teaser|/ads?/|vast', caseSensitive: false);

  /// Page ki video: pehle m3u8 (poori video, sab qualities), warna mp4. Na ho to null.
  static (List<String>, List<String>) sort(Iterable<String> urls) {
    final ok = urls.where((u) => !_bad.hasMatch(u)).toSet();
    bool hls(String u) => u.toLowerCase().contains('.m3u8');
    return (ok.where(hls).toList(), ok.where((u) => !hls(u)).toList());
  }

  static Future<void> _line = Future.value();

  /// Chhupa browser bhaari hai: list ke kai links ho to bhi ek waqt mein ek
  static Future<VideoInfo?> turn(Future<VideoInfo?> Function() f) {
    final r = _line.then((_) => f());
    _line = r.then((_) {}, onError: (_) {});
    return r;
  }

  static Future<VideoInfo?> info(String url) async {
    if (!Platform.isAndroid) return null;
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(TkWeb.ua);
    Map d = const {};
    var hls = <String>[], mp4 = <String>[];
    try {
      await c.loadRequest(Uri.parse(url));
      var extra = 0;
      for (var i = 0; i < 25 && hls.isEmpty; i++) {
        await Future.delayed(const Duration(seconds: 1));
        try {
          var r = (await c.runJavaScriptReturningResult(_js)).toString();
          if (r.startsWith('"')) r = jsonDecode(r) as String;
          if (!r.startsWith('{')) continue;
          d = jsonDecode(r) as Map;
          (hls, mp4) = sort((d['u'] as List).cast<String>());
        } catch (_) {}
        if (mp4.isNotEmpty && ++extra > 4) break; // mp4 mil gayi: m3u8 ka thora sa intezar
      }
    } finally {
      try {
        await c.loadRequest(Uri.parse('about:blank'));
      } catch (_) {}
    }
    final qs = <Quality>[
      if (hls.isNotEmpty && YtDlp.supported) Quality('ytdlpurl:${hls.first}', 'Best (HLS)'),
      for (final (i, u) in mp4.take(4).indexed)
        Quality('${LocalExtract.directPrefix}mp4|$u', mp4.length > 1 ? 'MP4 ${i + 1}' : 'MP4'),
    ];
    if (qs.isEmpty) return null;
    final t = '${d['t'] ?? ''}'.trim();
    return VideoInfo(
      url: url,
      title: t.isEmpty ? 'Video' : (t.length > 90 ? t.substring(0, 90) : t),
      thumbnail: '${d['i'] ?? ''}',
      uploader: '',
      duration: '',
      platform: Api.platformOf(url),
      qualities: qs,
    );
  }
}

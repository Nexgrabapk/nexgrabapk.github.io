import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'api.dart';
import 'local_extract.dart';
import 'page_find.dart';
import 'tk_web.dart';
import 'ytdlp.dart';

/// Universal: page ko chhupe browser mein khol kar dekho ke wo kaunsi video chalata hai (m3u8 / mp4).
/// Jab yt-dlp ka us site wala hissa toot jaye aur page ke code mein bhi link na ho. Tor on ho to ye bhi Tor se.
class PageWeb {
  PageWeb._();

  static const _js = r'''
(function(){
  try{
    var o=[], p=[];
    // Reddit: post ka apna player (tasveer + awaz ek saath wali MP4 files)
    var rp=document.querySelector('shreddit-post [packaged-media-json], [packaged-media-json]');
    if(rp){ try{ ((JSON.parse(rp.getAttribute('packaged-media-json')).playbackMp4s||{}).permutations||[]).forEach(function(x){
      var s=x.source||{}, d=s.dimensions||{}; if(s.url) p.push({u:s.url,h:Math.min(d.height||0,d.width||0)}); }); }catch(e){} }
    var rs=document.querySelector('shreddit-post shreddit-player[src], shreddit-player[src], shreddit-player-2[src]');
    if(!p.length&&rs&&/\.m3u8/.test(rs.getAttribute('src')||'')) p.push({u:rs.src&&/^http/.test(rs.src)?rs.src:rs.getAttribute('src'),h:0});
    // Jise page khud apni video kehta hai (link mein .mp4 ho ya na ho)
    var g=[];
    document.querySelectorAll('video').forEach(function(v){ var s=v.currentSrc||''; if(/^http/.test(s)&&g.indexOf(s)<0) g.push(s); });
    ['og:video:secure_url','og:video:url','og:video','twitter:player:stream'].forEach(function(k){
      var e=document.querySelector('meta[property="'+k+'"],meta[name="'+k+'"]'); if(e&&/^http/.test(e.content)&&g.indexOf(e.content)<0) g.push(e.content); });
    document.querySelectorAll('video').forEach(function(v){
      if((v.currentSrc||'').indexOf('http')==0) o.push(v.currentSrc);
      try{ v.muted=true; var p=v.play(); if(p&&p.catch) p.catch(function(){}); }catch(e){}
    });
    document.querySelectorAll('video source,link[as=fetch],link[as=video]').forEach(function(s){ o.push(s.src||s.href||''); });
    performance.getEntriesByType('resource').forEach(function(r){ o.push(r.name); });
    o=o.filter(function(u){ return /^https?:.*\.(m3u8|mpd|mp4|m4v|mkv|webm|avi|mov|3gp|3g2|flv|f4v|wmv|asf|mpg|mpeg|mpe|ogv|vob|divx|rmvb|rm)(\?|#|$)/i.test(u); });
    var m=document.querySelector('meta[property="og:title"]'), i=document.querySelector('meta[property="og:image"]');
    return JSON.stringify({p:p,g:g,u:o.slice(0,60),t:(m&&m.content)||document.title||'',i:(i&&i.content)||''});
  }catch(e){return ''}
})()''';

  static final _bad = RegExp(r'preview|trailer|thumb|sprite|teaser|/ads?/|vast', caseSensitive: false);

  /// Page ki video: pehle m3u8 (poori video, sab qualities), warna mp4. Na ho to null.
  static (List<String>, List<String>) sort(Iterable<String> urls) {
    final ok = urls.where((u) => !_bad.hasMatch(u)).toSet();
    bool hls(String u) => PageFind.stream.hasMatch(u);
    return (ok.where(hls).toList(), ok.where((u) => !hls(u)).toList());
  }

  static Future<void> _line = Future.value();

  /// Chhupa browser bhaari hai: list ke kai links ho to bhi ek waqt mein ek
  static Future<VideoInfo?> turn(Future<VideoInfo?> Function() f) {
    final r = _line.then((_) => f());
    _line = r.then((_) {}, onError: (_) {});
    return r;
  }

  static final _tried = <String>{};

  /// Page ki apni batayi hui video: Reddit ke player ki files, ya og:video (jab wo waqai video file ho)
  static Future<List<Quality>> _named(Map d, String url, bool meta) async {
    final p = named(d['p'] as List? ?? const []);
    if (p.isNotEmpty || !meta) return p;
    for (final u in (d['g'] as List? ?? const []).map((e) => '$e')) {
      if (PageFind.stream.hasMatch(u) || !_tried.add(u)) continue;
      final (n, x) = await PageFind.isVideo(Dio(BaseOptions(connectTimeout: const Duration(seconds: 10))), u, url);
      if (n >= 0) return [Quality('${LocalExtract.directPrefix}$x|$u', x.toUpperCase(), n > 0 ? PageFind.mb(n) : null)];
    }
    return const [];
  }

  static List<Quality> named(List p) {
    final l = p.whereType<Map>().where((x) => '${x['u']}'.startsWith('http')).toList()
      ..sort((a, b) => ((b['h'] ?? 0) as num).compareTo((a['h'] ?? 0) as num));
    return [
      for (final x in l)
        if (PageFind.stream.hasMatch('${x['u']}')) ...[if (YtDlp.supported) Quality('ytdlpurl:${x['u']}', 'Best (HLS)')]
        else Quality('${LocalExtract.directPrefix}mp4|${x['u']}', (x['h'] as num) > 0 ? '${x['h']}p (MP4)' : 'MP4'),
    ];
  }

  static Future<VideoInfo?> info(String url) async {
    if (!Platform.isAndroid) return null;
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(TkWeb.ua);
    Map d = const {};
    var hls = <String>[], mp4 = <String>[];
    var named = <Quality>[];
    _tried.clear();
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
          named = await _named(d, url, i >= 4 && mp4.isEmpty);
          if (named.isNotEmpty) break;
          (hls, mp4) = sort((d['u'] as List).cast<String>());
        } catch (_) {}
        if (mp4.isNotEmpty && ++extra > 4) break; // mp4 mil gayi: m3u8 ka thora sa intezar
      }
    } finally {
      try {
        await c.loadRequest(Uri.parse('about:blank'));
      } catch (_) {}
    }
    final qs = named.isNotEmpty ? named : <Quality>[
      if (hls.isNotEmpty && YtDlp.supported) Quality('ytdlpurl:${hls.first}', 'Best (HLS)'),
      for (final (i, u) in mp4.take(4).indexed)
        Quality('${LocalExtract.directPrefix}${PageFind.extOf(u)}|$u', '${PageFind.extOf(u).toUpperCase()}${mp4.length > 1 ? ' ${i + 1}' : ''}'),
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

import 'dart:convert';

import 'package:dio/dio.dart';

import 'api.dart';
import 'tk_web.dart';
import 'ytdlp.dart';

/// Page ke code mein se video: wo link bhi jin ke aakhir mein ".mp4" nahi hota (Snapchat waghera).
class PageFind {
  PageFind._();

  static const direct = 'direct:'; // LocalExtract.directPrefix
  /// Video file ke tamam aam format (ek hi jagah: page, browser aur seedhe link sab yahi dekhte hain)
  static const exts = 'mp4|m4v|mkv|webm|avi|mov|3gp|3g2|flv|f4v|wmv|asf|mpg|mpeg|mpe|ogv|vob|divx|rmvb|rm|ts|m2ts|mts';
  static final videoFile = RegExp('\\.($exts)/?(?:[?#]|\$)', caseSensitive: false);
  static final stream = RegExp(r'\.(m3u8|mpd)(?:[?#]|$)', caseSensitive: false);

  /// Link ka format, na likha ho to content-type se, warna mp4
  static String extOf(String u, [String ct = '']) {
    final x = videoFile.firstMatch(u)?.group(1)?.toLowerCase();
    if (x != null) return x;
    const t = {
      'webm': 'webm', 'matroska': 'mkv', 'quicktime': 'mov', 'msvideo': 'avi', 'avi': 'avi', 'x-flv': 'flv', 'ms-wmv': 'wmv',
      'ms-asf': 'asf', '3gpp': '3gp', 'mp2t': 'ts', 'video/mpeg': 'mpg', 'video/ogg': 'ogv',
    };
    for (final e in t.entries) {
      if (ct.contains(e.key)) return e.value;
    }
    return 'mp4';
  }

  static final _web = {
    'User-Agent': TkWeb.ua,
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9',
  };

  static bool _host(String u, List<String> l) {
    final h = (Uri.tryParse(u)?.host ?? '').toLowerCase();
    return l.any((d) => h == d || h.endsWith('.$d'));
  }

  static bool isSnap(String u) => _host(u, const ['snapchat.com']);
  static bool isReddit(String u) => _host(u, const ['reddit.com', 'redd.it']);

  static String unesc(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&#x27;', "'")
      .replaceAll('&#x2F;', '/')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');

  /// Saare meta tags: naam -> pehli qeemat (property / name kisi bhi jagah ho)
  static Map<String, String> metas(String html) {
    final out = <String, String>{};
    for (final m in RegExp(r'<meta\s[^>]*>', caseSensitive: false).allMatches(html)) {
      final t = m.group(0)!;
      String at(String n) {
        final x = RegExp('\\b$n\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')', caseSensitive: false).firstMatch(t);
        return unesc(x?.group(1) ?? x?.group(2) ?? '');
      }

      final k = (at('property').isNotEmpty ? at('property') : at('name')).toLowerCase(), v = at('content');
      if (k.isNotEmpty && v.isNotEmpty) out.putIfAbsent(k, () => v);
    }
    return out;
  }

  /// Page khud jise apni video kehta hai (og:video, twitter stream, schema.org contentUrl, Snapchat ka data)
  static List<String> named(String url, String html) {
    final m = metas(html), out = <String>[];
    void add(Object? u) {
      final s = '${u ?? ''}'.trim();
      if (s.startsWith('http') && !out.contains(s)) out.add(s);
    }

    for (final k in const ['og:video:secure_url', 'og:video:url', 'og:video', 'twitter:player:stream']) {
      add(m[k]);
    }
    for (final s in RegExp(r'<script[^>]*type="?application/ld\+json"?[^>]*>([\s\S]*?)</script>', caseSensitive: false).allMatches(html)) {
      try {
        void walk(Object? o) {
          if (o is List) o.forEach(walk);
          if (o is Map) {
            if ('${o['@type']}'.contains('VideoObject')) add(o['contentUrl']);
            o.values.forEach(walk);
          }
        }

        walk(jsonDecode(s.group(1)!));
      } catch (_) {}
    }
    if (isSnap(url) && out.isEmpty) {
      final id = RegExp(r'/spotlight/(\w+)').firstMatch(url)?.group(1);
      final s = RegExp(r'<script[^>]*id="__NEXT_DATA__"[^>]*>([\s\S]*?)</script>').firstMatch(html)?.group(1);
      try {
        final f = jsonDecode(s!)['props']['pageProps']['spotlightFeed']['spotlightStories'] as List;
        for (final x in f) {
          if (id == null || x['story']['storyId']['value'] == id) {
            add(x['metadata']['videoMetadata']['contentUrl']);
            break;
          }
        }
      } catch (_) {}
    }
    return out;
  }

  /// Link waqai video file hai? (og:video aksar sirf player ka page hota hai.) (size bytes, format); na ho to size -1
  static Future<(int, String)> isVideo(Dio dio, String u, String referer) async {
    try {
      final r = await dio.get<ResponseBody>(u,
          options: Options(
              responseType: ResponseType.stream,
              headers: {'User-Agent': TkWeb.ua, 'Range': 'bytes=0-0', 'Referer': referer},
              receiveTimeout: const Duration(seconds: 15),
              validateStatus: (s) => s != null && s < 400));
      final ct = (r.headers.value('content-type') ?? '').toLowerCase();
      final cr = RegExp(r'/(\d+)$').firstMatch(r.headers.value('content-range') ?? '')?.group(1);
      final n = int.tryParse(cr ?? (r.statusCode == 200 ? r.headers.value('content-length') ?? '' : '')) ?? 0;
      final sub = r.data?.stream.listen((_) {});
      await sub?.cancel(); // poori video yahan nahi utarni
      return (ct.startsWith('video/') || (ct.contains('octet-stream') && n > 50000) ? n : -1, extOf(u, ct));
    } catch (_) {
      return (-1, '');
    }
  }

  static String mb(int n) => n > 0 ? '${(n / 1048576).toStringAsFixed(1)} MB' : '';

  /// Page ki apni batayi hui video (Snapchat aur bohat si doosri sites)
  static Future<VideoInfo?> fromHtml(Dio dio, String url, String html) async {
    final m = metas(html);
    for (final u in named(url, html).take(4)) {
      if (stream.hasMatch(u)) {
        if (!YtDlp.supported) continue;
        return _info(url, m, [Quality('ytdlpurl:$u', 'Best (HLS)')]);
      }
      final (n, x) = await isVideo(dio, u, url);
      if (n < 0) continue;
      final w = int.tryParse(m['og:video:width'] ?? '') ?? 0, h = int.tryParse(m['og:video:height'] ?? '') ?? 0;
      final p = w > 0 && h > 0 ? (w < h ? w : h) : 0;
      return _info(url, m, [Quality('$direct$x|$u', p > 0 ? '${p}p (${x.toUpperCase()})' : x.toUpperCase(), n > 0 ? mb(n) : null)]);
    }
    return null;
  }

  static VideoInfo _info(String url, Map<String, String> m, List<Quality> q) {
    var t = Api.whole(m['og:title'] ?? m['twitter:title'] ?? '').trim();
    if (t.length > 90) t = Api.whole(t.substring(0, 90)).trim();
    return VideoInfo(
        url: url,
        title: t.isEmpty ? '${Api.platformOf(url)} video' : t,
        thumbnail: m['og:image'] ?? '',
        uploader: '',
        duration: '',
        platform: Api.platformOf(url),
        qualities: q);
  }

  static Dio _dio() => Dio(BaseOptions(connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 25)));

  /// Snapchat Spotlight / share link: public page, login nahi
  static Future<VideoInfo?> snap(String url, {Dio? via}) async {
    final dio = via ?? _dio();
    final r = await dio.get<String>(url, options: Options(responseType: ResponseType.plain, headers: _web));
    return fromHtml(dio, r.realUri.hasScheme ? '${r.realUri}' : url, r.data ?? '');
  }

  /// Reddit post: public JSON (login nahi). Reddit mana kare to null -> chhupa browser / yt-dlp
  static Future<VideoInfo?> reddit(String url, {Dio? via, Future<VideoInfo> Function(String url)? other}) async {
    final dio = via ?? _dio();
    var u = url;
    // App ka share link (/r/x/s/abc) aur redd.it: asli post tak
    if (!u.contains('/comments/')) {
      final r = await dio.get<String>(u, options: Options(responseType: ResponseType.plain, headers: _web, validateStatus: (_) => true));
      u = '${r.realUri}';
    }
    final id = RegExp(r'/comments/(\w+)').firstMatch(u)?.group(1);
    if (id == null) return null;
    final r = await dio.get('https://www.reddit.com/comments/$id/.json',
        queryParameters: {'raw_json': 1}, options: Options(headers: {..._web, 'Accept': 'application/json'}));
    final d = r.data is String ? jsonDecode(r.data as String) : r.data;
    final p = d[0]['data']['children'][0]['data'] as Map;
    final i = redditPost(url, p);
    if (i != null) return i;
    // Post mein sirf kisi doosri site ki video hai (YouTube, Streamable...): wahi link
    final ext = '${p['url_overridden_by_dest'] ?? ''}';
    if (other != null && p['is_video'] != true && ext.startsWith('http') && !isReddit(ext) && !ext.contains('redditmedia')) return other(ext);
    return null;
  }

  static VideoInfo? redditPost(String url, Map p0) {
    var p = p0;
    final cp = p['crosspost_parent_list'];
    if (p['secure_media'] == null && p['media'] == null && cp is List && cp.isNotEmpty) p = cp.first as Map;
    final qs = <Quality>[];
    final sm = p['secure_media'] ?? p['media'];
    final v = sm is Map ? sm['reddit_video'] : null;
    if (v is Map) {
      final hls = unesc('${v['hls_url'] ?? ''}');
      // Reddit tasveer aur awaz alag rakhta hai: HLS dono jor deta hai
      if (hls.startsWith('http') && YtDlp.supported) {
        qs.add(Quality('ytdlpurl:$hls', 'Best (HLS)'));
      } else if ('${v['fallback_url'] ?? ''}'.startsWith('http')) {
        qs.add(Quality('${direct}mp4|${unesc('${v['fallback_url']}')}', '${v['height'] ?? ''}p (${v['has_audio'] == true ? 'bina awaz' : 'MP4'})'));
      }
    }
    void pic(String x) {
      if (!x.startsWith('http')) return;
      final e = RegExp(r'\.(jpe?g|png|gif|webp)(\?|$)', caseSensitive: false).firstMatch(x)?.group(1)?.toLowerCase();
      if (e != null) qs.add(Quality('$direct$e|$x', '${e == 'gif' ? 'GIF' : 'Photo'} ${qs.length + 1} (original)'));
    }

    if (qs.isEmpty) {
      final g = p['gallery_data'], mm = p['media_metadata'];
      if (g is Map && mm is Map) {
        for (final x in (g['items'] as List? ?? const []).whereType<Map>()) {
          final s = (mm['${x['media_id']}'] as Map?)?['s'] as Map?;
          pic(unesc('${s?['gif'] ?? s?['u'] ?? ''}'));
        }
      } else {
        pic(unesc('${p['url_overridden_by_dest'] ?? ''}'));
      }
    }
    if (qs.isEmpty) return null;
    var t = Api.whole('${p0['title'] ?? ''}').trim();
    if (t.length > 90) t = Api.whole(t.substring(0, 90)).trim();
    final th = unesc('${p['thumbnail'] ?? ''}');
    return VideoInfo(
        url: url, title: t.isEmpty ? 'Reddit post' : t, thumbnail: th.startsWith('http') ? th : '', uploader: '${p0['author'] ?? ''}',
        duration: '', platform: 'Reddit', qualities: qs);
  }
}

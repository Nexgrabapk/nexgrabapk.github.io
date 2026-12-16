import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'api.dart';
import 'bg.dart';
import 'ig_web.dart';
import 'tk_web.dart';
import 'ytdlp.dart';

/// Phone par khud video nikaalna (server ke baghair). Na ho sake to null -> server.
class LocalExtract {
  LocalExtract._();

  static const directPrefix = 'direct:';

  static bool isYouTube(String u) {
    final h = (Uri.tryParse(u)?.host ?? '').toLowerCase();
    return h.endsWith('youtube.com') || h == 'youtu.be' || h.endsWith('.youtu.be');
  }

  static bool isX(String u) {
    final h = (Uri.tryParse(u)?.host ?? '').toLowerCase();
    return (h.endsWith('twitter.com') || h == 'x.com' || h.endsWith('.x.com')) && u.contains('/status');
  }

  static bool isInstagram(String u) {
    final h = (Uri.tryParse(u)?.host ?? '').toLowerCase();
    return h.endsWith('instagram.com') && RegExp(r'/(p|reel|reels|tv)/[^/?#]+').hasMatch(u);
  }

  static bool isTelegram(String u) {
    final h = (Uri.tryParse(u)?.host ?? '').toLowerCase();
    return (h == 't.me' || h == 'telegram.me' || h.endsWith('.t.me')) && RegExp(r'/\d+').hasMatch(Uri.parse(u).path);
  }

  static Future<VideoInfo?> tryInfo(String url) async {
    try {
      if (isYouTube(url)) return await _youtube(url);
      if (isX(url)) return await _x(url);
      // Instagram Tor ko rokta hai - isliye Tor on ho tab bhi pehle seedha
      if (isInstagram(url)) return await instagram(url);
      if (isTelegram(url)) return await telegram(url);
      // TikTok: app ke andar ka browser (bina login) - phone ka yt-dlp TikTok par 'login karo' page pata tha
      if (TkWeb.isTikTok(url)) return await TkWeb.info(url);
    } on ApiException {
      rethrow;
    } catch (_) {}
    return null;
  }

  /// Universal: kisi bhi page ke andar chhupe video links (mp4 / m3u8) khud dhoondo.
  /// Jab yt-dlp ka us site wala hissa toot jaye (site ne page badla) tab bhi kaam kare.
  static Future<VideoInfo?> pageMedia(String url, {Dio? via}) async {
    final dio = via ??
        Dio(BaseOptions(connectTimeout: const Duration(seconds: 25), receiveTimeout: const Duration(seconds: 40)));
    final r = await dio.get<String>(url,
        options: Options(responseType: ResponseType.plain, headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
          'Accept-Language': 'en-US,en;q=0.9',
        }));
    final html = r.data ?? '';
    final norm = html
        .replaceAll(r'\/', '/')
        .replaceAll(r'/', '/')
        .replaceAll(r'&', '&')
        .replaceAll('&amp;', '&');
    final re = RegExp(r'https?://[^\s"<>\\]+?\.(?:mp4|m3u8)(?:\?[^\s"<>\\]*)?', caseSensitive: false);
    final bad = RegExp(r'preview|trailer|thumb|sprite|teaser|/ads?/|vast|\.jpg|\.webp', caseSensitive: false);
    final mp4 = <int, String>{};
    final hls = <String>[];
    for (final m in re.allMatches(norm)) {
      final u = m.group(0)!.replaceAll("'", '');
      if (bad.hasMatch(u)) continue;
      if (u.toLowerCase().contains('.m3u8')) {
        if (!hls.contains(u)) hls.add(u);
      } else {
        final h = int.tryParse(RegExp(r'(\d{3,4})p').firstMatch(u)?.group(1) ?? '') ?? 0;
        mp4.putIfAbsent(h, () => u);
      }
    }
    if (mp4.isEmpty && hls.isEmpty) return null;
    String meta(String prop) =>
        RegExp('<meta[^>]+(?:property|name)="$prop"[^>]+content="([^"]*)"').firstMatch(html)?.group(1) ??
        RegExp('<meta[^>]+content="([^"]*)"[^>]+(?:property|name)="$prop"').firstMatch(html)?.group(1) ??
        '';
    var title = meta('og:title');
    if (title.isEmpty) title = RegExp(r'<title>([^<]*)</title>').firstMatch(html)?.group(1)?.trim() ?? 'Video';
    title = title.replaceAll('&amp;', '&').replaceAll('&quot;', '"').replaceAll('&#39;', "'");
    final qs = <Quality>[];
    // HLS: sab qualities ek saath, yt-dlp sab se behtar chunta hai
    if (hls.isNotEmpty && YtDlp.supported) qs.add(Quality('ytdlpurl:${hls.first}', 'Best (HLS)'));
    final hs = mp4.keys.toList()..sort((a, b) => b.compareTo(a));
    for (final h in hs) {
      qs.add(Quality('${directPrefix}mp4|${mp4[h]}', h > 0 ? '${h}p (MP4)' : 'MP4'));
    }
    if (qs.isEmpty) return null;
    return VideoInfo(
      url: url,
      title: title,
      thumbnail: meta('og:image').replaceAll('&amp;', '&'),
      uploader: '',
      duration: '',
      platform: Api.platformOf(url),
      qualities: qs,
    );
  }

  /// Telegram public channel post (t.me/channel/123): video, photos, GIF
  static Future<VideoInfo?> telegram(String url, {Dio? via}) async {
    final u = Uri.parse(url);
    final seg = u.pathSegments.where((e) => e.isNotEmpty && e != 's').toList();
    if (seg.length < 2 || seg.first == 'c') {
      throw ApiException('Ye private Telegram chat/group hai. Sirf public channel ke post download ho sakte hain.');
    }
    final ch = seg[0], id = seg[1];
    final dio = via ??
        Dio(BaseOptions(connectTimeout: const Duration(seconds: 20), receiveTimeout: const Duration(seconds: 30)));
    final r = await dio.get<String>('https://t.me/$ch/$id?embed=1&mode=tme',
        options: Options(responseType: ResponseType.plain, headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0 Safari/537.36',
        }));
    final html = r.data ?? '';
    String dec(String x) => x.replaceAll('&amp;', '&').replaceAll('&quot;', '"').replaceAll('&#39;', "'");
    final qs = <Quality>[];
    final seen = <String>{};
    var v = 0, p = 0;
    for (final m in RegExp(r'<video[^>]+src="([^"]+)"').allMatches(html)) {
      final s = dec(m.group(1)!);
      if (seen.add(s)) {
        v++;
        qs.add(Quality('${directPrefix}mp4|$s', 'Video $v'));
      }
    }
    var thumb = '';
    for (final m in RegExp(r"tgme_widget_message_(?:photo_wrap|video_thumb)[^>]*background-image:url\('([^']+)'\)").allMatches(html)) {
      final s = dec(m.group(1)!);
      if (thumb.isEmpty) thumb = s;
      if (m.group(0)!.contains('photo_wrap') && seen.add(s)) {
        p++;
        qs.add(Quality('${directPrefix}jpg|$s', 'Photo $p'));
      }
    }
    if (qs.isEmpty) {
      if (html.contains('tgme_widget_message_document') || html.contains('Please open Telegram to view this post')) {
        throw ApiException('Ye Telegram post web par nahi khulta (file/document ya bari video). Sirf Telegram app se mil sakta hai.');
      }
      return null;
    }
    var title = RegExp(r'class="tgme_widget_message_text[^"]*"[^>]*>([\s\S]*?)</div>').firstMatch(html)?.group(1) ?? '';
    title = dec(title.replaceAll(RegExp(r'<[^>]+>'), ' ')).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.length > 80) title = title.substring(0, 80);
    if (v > 0 && YtDlp.supported) qs.add(const Quality('ytdlp:audio', 'MP3 Audio'));
    return VideoInfo(
      url: url,
      title: title.isEmpty ? 'Telegram $ch $id' : title,
      thumbnail: thumb,
      uploader: ch,
      duration: '',
      platform: 'Telegram',
      qualities: qs,
    );
  }

  /// Instagram (public reels/posts) login ke baghair - yt-dlp fail ho to.
  /// Account wali koshish ka asal jawab (error mein dikhane ke liye)
  static String lastIgError = '';

  /// [account] false = sirf bina login (public). true = sirf aap ke account se (browser ke andar).
  static Future<VideoInfo?> instagram(String url, {Dio? via, bool account = false}) async {
    lastIgError = '';
    final dio = via ??
        Dio(BaseOptions(connectTimeout: const Duration(seconds: 12), receiveTimeout: const Duration(seconds: 20)));
    // Share wale links (instagram.com/share/...) pehle asli reel link par le jate hain
    if (url.contains('/share/')) {
      try {
        final r = await dio.get<String>(url,
            options: Options(responseType: ResponseType.plain, followRedirects: true, headers: {
              'User-Agent': 'Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
            }));
        url = r.realUri.toString();
      } catch (_) {}
    }
    final code = RegExp(r'/(?:p|reel|reels|tv)/([A-Za-z0-9_-]+)').firstMatch(url)?.group(1);
    if (code == null) return null;
    const ua = 'Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36';
    final qs = <Quality>[];
    var title = '', user = '', thumb = '';
    final seen = <String>{};
    var vNo = 0, pNo = 0;

    void addNode(dynamic n) {
      if (n is! Map) return;
      if (thumb.isEmpty) thumb = (n['display_url'] ?? '').toString();
      final v = n['video_url'];
      if (v is String && v.isNotEmpty && seen.add(v)) {
        vNo++;
        qs.add(Quality('${directPrefix}mp4|$v', 'Video $vNo (phone)'));
      } else if (n['is_video'] != true) {
        final d = (n['display_url'] ?? '').toString();
        if (d.isNotEmpty && seen.add(d)) {
          pNo++;
          qs.add(Quality('${directPrefix}jpg|$d', 'Photo $pNo (original)'));
        }
      }
    }

    void readMedia(dynamic m) {
      if (m is! Map) return;
      user = user.isNotEmpty ? user : ((m['owner'] as Map?)?['username'] ?? '').toString();
      final edges = (((m['edge_media_to_caption'] as Map?)?['edges']) as List?) ?? const [];
      if (title.isEmpty && edges.isNotEmpty) title = (((edges.first as Map)['node'] as Map?)?['text'] ?? '').toString();
      final side = ((m['edge_sidecar_to_children'] as Map?)?['edges']) as List?;
      if (side != null && side.isNotEmpty) {
        for (final e in side) {
          addNode((e as Map)['node']);
        }
      } else {
        addNode(m);
      }
    }

    // Mobile API wala item (video_versions / image_versions2)
    void readItem(dynamic it) {
      if (it is! Map) return;
      user = user.isNotEmpty ? user : ((it['user'] as Map?)?['username'] ?? '').toString();
      if (title.isEmpty) title = ((it['caption'] as Map?)?['text'] ?? '').toString();
      final kids = it['carousel_media'];
      for (final c in (kids is List && kids.isNotEmpty) ? kids : [it]) {
        if (c is! Map) continue;
        final img = (((c['image_versions2'] as Map?)?['candidates']) as List?);
        final imgUrl = (img != null && img.isNotEmpty) ? ((img.first as Map)['url'] ?? '').toString() : '';
        if (thumb.isEmpty) thumb = imgUrl;
        final vv = c['video_versions'];
        if (vv is List && vv.isNotEmpty) {
          final v = ((vv.first as Map)['url'] ?? '').toString();
          if (v.isNotEmpty && seen.add(v)) {
            vNo++;
            qs.add(Quality('${directPrefix}mp4|$v', 'Video $vNo (HD)'));
          }
        } else if (imgUrl.isNotEmpty && seen.add(imgUrl)) {
          pNo++;
          qs.add(Quality('${directPrefix}jpg|$imgUrl', 'Photo $pNo (original)'));
        }
      }
    }

    const desk = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
    // Tor par account kabhi nahi (doosre mulk se login = account par shak)
    final cookie = account ? await Bg.cookies('https://www.instagram.com/') : '';

    // 1) Account connected ho to: wahi web API jo instagram.com browser mein khud chalata hai
    //    (usi browser pehchaan se jis se login hua - account par koi shak nahi padta)
    if (account && !cookie.contains('sessionid=')) {
      lastIgError = 'account connected nahi mila (Instagram ki login cookie app mein nahi)';
    }
    if (cookie.contains('sessionid=')) {
      try {
        const abc = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
        var id = BigInt.zero;
        for (final ch in code.substring(0, min(code.length, 11)).split('')) {
          id = id * BigInt.from(64) + BigInt.from(abc.indexOf(ch));
        }
        // Browser (WebView) ke andar se - wahi jagah jahan login hua. Bahar se cookie bhejne par
        // Instagram login khatam kar deta tha.
        final raw = await IgWeb.mediaInfo('$id');
        if (raw != null) {
          final nl = raw.indexOf('\n');
          final st = int.tryParse(nl > 0 ? raw.substring(0, nl) : '') ?? 0;
          final text = nl > 0 ? raw.substring(nl + 1) : raw;
          if (text.trimLeft().startsWith('<')) {
            final l = text.toLowerCase();
            lastIgError = (l.contains('challenge') || l.contains('checkpoint'))
                ? 'Instagram verification maang raha hai. Settings > Accounts > Instagram khol kar verify karein.'
                : 'Instagram ne login nahi maana (session khatam). Settings > Accounts > Instagram khol kar dobara login karein.';
          } else {
            dynamic body;
            try {
              body = jsonDecode(text);
            } catch (_) {}
            final items = (body is Map) ? body['items'] : null;
            if (items is List && items.isNotEmpty) {
              readItem(items.first);
              if (qs.isEmpty) lastIgError = 'post mili magar video/photo ka link nahi';
            } else {
              final msg = (body is Map) ? (body['message'] ?? '').toString() : '';
              lastIgError = 'HTTP $st ${msg.isNotEmpty ? msg : text.substring(0, min(140, text.length))}';
            }
          }
        }
      } catch (e) {
        lastIgError = 'browser se jawab nahi aaya ($e)';
      }
    }

    // 2) Web GraphQL POST (jaisa instagram.com khud karta hai)
    if (qs.isEmpty && !account) {
      try {
        final r = await dio.post('https://www.instagram.com/graphql/query',
            data: {
              'av': '0',
              '__d': 'www',
              '__user': '0',
              '__a': '1',
              'lsd': 'AVqbxe3J_YA',
              'fb_api_caller_class': 'RelayModern',
              'fb_api_req_friendly_name': 'PolarisPostActionLoadPostQueryQuery',
              'variables': '{"shortcode":"$code","fetch_tagged_user_count":null,"hoisted_comment_id":null,"hoisted_reply_id":null}',
              'server_timestamps': 'true',
              'doc_id': '8845758582119845',
            },
            options: Options(contentType: Headers.formUrlEncodedContentType, headers: {
              'User-Agent': desk,
              'X-FB-LSD': 'AVqbxe3J_YA',
              'X-ASBD-ID': '129477',
              'X-IG-App-ID': '936619743392459',
              'X-FB-Friendly-Name': 'PolarisPostActionLoadPostQueryQuery',
              'Origin': 'https://www.instagram.com',
              'Referer': 'https://www.instagram.com/p/$code/',
              'Sec-Fetch-Site': 'same-origin',
            }));
        var body = r.data;
        if (body is String) body = jsonDecode(body);
        if (body is Map && body['data'] is Map) readMedia((body['data'] as Map)['xdt_shortcode_media']);
      } catch (_) {}
    }

    // 3) Web GraphQL GET
    if (qs.isEmpty && !account) {
      try {
        final vars = Uri.encodeQueryComponent('{"shortcode":"$code"}');
        final r = await dio.get('https://www.instagram.com/graphql/query/?doc_id=8845758582119845&variables=$vars',
            options: Options(headers: {
              'User-Agent': desk,
              'X-IG-App-ID': '936619743392459',
              'Referer': 'https://www.instagram.com/',
            }));
        var body = r.data;
        if (body is String) body = jsonDecode(body);
        if (body is Map && body['data'] is Map) readMedia((body['data'] as Map)['xdt_shortcode_media']);
      } catch (_) {}
    }

    // 4) ?__a=1 JSON
    if (qs.isEmpty && !account) {
      try {
        final r = await dio.get('https://www.instagram.com/p/$code/?__a=1&__d=dis',
            options: Options(headers: {'User-Agent': desk, 'X-IG-App-ID': '936619743392459'}));
        var body = r.data;
        if (body is String) body = jsonDecode(body);
        if (body is Map) {
          final items = body['items'];
          if (items is List && items.isNotEmpty) readItem(items.first);
          final gq = body['graphql'];
          if (qs.isEmpty && gq is Map) readMedia(gq['shortcode_media']);
        }
      } catch (_) {}
    }

    // 5) Embed page (andar JSON double-escaped hota hai)
    if (qs.isEmpty && !account) {
      for (final path in ['embed/captioned/', 'embed/']) {
        if (qs.isNotEmpty) break;
        try {
          final r = await dio.get<String>('https://www.instagram.com/p/$code/$path',
              options: Options(responseType: ResponseType.plain, headers: {'User-Agent': desk}));
          final html = r.data ?? '';
          String unesc(String x) {
            var o = x;
            for (var i = 0; i < 3; i++) {
              o = o.replaceAll(r'\\', r'\').replaceAll(r'\/', '/').replaceAll(r'&', '&').replaceAll('&amp;', '&');
            }
            return o;
          }
          for (final m in RegExp(r'video_url\\*"\s*:\s*\\*"((?:[^"\\]|\\.)+?)\\*"').allMatches(html)) {
            final v = unesc(m.group(1)!);
            if (v.startsWith('http') && seen.add(v)) {
              vNo++;
              qs.add(Quality('${directPrefix}mp4|$v', 'Video $vNo (phone)'));
            }
          }
          if (thumb.isEmpty) {
            final t = RegExp(r'display_url\\*"\s*:\s*\\*"((?:[^"\\]|\\.)+?)\\*"').firstMatch(html)?.group(1);
            if (t != null) thumb = unesc(t);
          }
          if (qs.isEmpty) {
            final img = RegExp(r'class="EmbeddedMediaImage"[^>]*src="([^"]+)"').firstMatch(html)?.group(1);
            if (img != null) {
              qs.add(Quality('${directPrefix}jpg|${unesc(img)}', 'Photo 1 (original)'));
              if (thumb.isEmpty) thumb = unesc(img);
            }
          }
          if (title.isEmpty) {
            final c = RegExp(r'class="Caption"[^>]*>([\s\S]*?)</div>').firstMatch(html)?.group(1) ?? '';
            title = c.replaceAll(RegExp(r'<[^>]+>'), ' ');
          }
        } catch (_) {}
      }
    }
    if (qs.isEmpty) return null;
    if (vNo > 0 && YtDlp.supported) qs.add(const Quality('ytdlp:audio', 'MP3 Audio'));
    title = title.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.length > 80) title = title.substring(0, 80);
    return VideoInfo(
      url: url,
      title: title.isEmpty ? 'Instagram $code' : title,
      thumbnail: thumb,
      uploader: user,
      duration: '',
      platform: 'Instagram',
      qualities: qs,
    );
  }

  static String _fmtDur(Duration? d) {
    if (d == null) return '';
    final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
  }

  static String _mb(int b) => b <= 0 ? '' : '${(b / 1048576).toStringAsFixed(1)} MB';

  // ---------- YouTube ----------
  static Future<VideoInfo?> _youtube(String url) async {
    final yt = YoutubeExplode();
    try {
      final video = await yt.videos.get(url);
      final manifest = await yt.videos.streamsClient.getManifest(video.id);
      final qs = <Quality>[];
      final muxed = manifest.muxed.toList()
        ..sort((a, b) => b.videoResolution.height.compareTo(a.videoResolution.height));
      final seen = <int>{};
      for (final m in muxed) {
        final hgt = m.videoResolution.height;
        if (!seen.add(hgt)) continue;
        qs.add(Quality('$directPrefix${m.container.name}|${m.url}', '${hgt}p (phone)', _mb(m.size.totalBytes)));
      }
      final audio = manifest.audioOnly.where((a) => a.container.name == 'mp4').toList();
      if (audio.isNotEmpty) {
        audio.sort((a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
        final a = audio.first;
        qs.add(Quality('${directPrefix}m4a|${a.url}', 'Audio M4A (phone)', _mb(a.size.totalBytes)));
      }
      if (qs.isEmpty) return null;
      // Baqi saari qualities (1080p..360p) + MP3: Android par phone ka yt-dlp, warna server
      final pre = YtDlp.supported ? 'ytdlp:' : '';
      final tag = YtDlp.supported ? '' : ' (server)';
      final have = qs.map((q) => q.label.split('p').first).toSet();
      for (final h in const [1080, 720, 480, 360]) {
        if (!have.contains('$h')) qs.add(Quality('$pre$h', '${h}p$tag'));
      }
      qs.add(Quality('${pre}audio', 'MP3$tag'));
      return VideoInfo(
        url: url,
        title: video.title,
        thumbnail: video.thumbnails.highResUrl,
        uploader: video.author,
        duration: _fmtDur(video.duration),
        platform: 'YouTube',
        qualities: qs,
      );
    } finally {
      yt.close();
    }
  }

  // ---------- X / Twitter ----------
  static double _nextUp(double x) {
    final b = ByteData(8)..setFloat64(0, x);
    final i = b.getInt64(0);
    b.setInt64(0, x >= 0 ? i + 1 : i - 1);
    return b.getFloat64(0);
  }

  /// JavaScript ka Number.toString(36) (fraction ke saath)
  static String _radix36(double v) {
    const ch = '0123456789abcdefghijklmnopqrstuvwxyz';
    var ip = v.floor();
    var fp = v - ip;
    var delta = max(0.5 * (_nextUp(v) - v), _nextUp(0.0));
    final frac = StringBuffer();
    if (fp >= delta) {
      do {
        fp *= 36;
        delta *= 36;
        final d = fp.floor();
        frac.write(ch[d]);
        fp -= d;
      } while (fp >= delta && frac.length < 30);
    }
    var ints = '';
    if (ip == 0) ints = '0';
    while (ip > 0) {
      ints = ch[ip % 36] + ints;
      ip ~/= 36;
    }
    return frac.isEmpty ? ints : '$ints.$frac';
  }

  static String xToken(String id) =>
      _radix36((double.parse(id) / 1e15) * pi).replaceAll(RegExp(r'(0+|\.)'), '');

  static Future<VideoInfo?> _x(String url) async {
    final id = RegExp(r'status(?:es)?/(\d+)').firstMatch(url)?.group(1);
    if (id == null) return null;
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 30),
      headers: {'User-Agent': 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/124 Mobile Safari/537.36'},
    ));
    Map? data;
    for (final tok in [xToken(id), 'a']) {
      try {
        final r = await dio.get('https://cdn.syndication.twimg.com/tweet-result',
            queryParameters: {'id': id, 'lang': 'en', 'token': tok});
        if (r.data is Map) {
          data = r.data as Map;
          break;
        }
      } catch (_) {}
    }
    if (data == null) return await _fx(id, url, dio);
    // Post ki saari media: videos/GIF (har ek alag), quote wali post bhi, aur photos.
    final qs = <Quality>[];
    final seenUrls = <String>{};
    var vNo = 0, pNo = 0;
    String thumb = '';

    void fromMedia(dynamic m) {
      if (m is! Map) return;
      final type = (m['type'] ?? '').toString(); // video, animated_gif, photo
      if (thumb.isEmpty) thumb = (m['media_url_https'] ?? '').toString();
      final vi = m['video_info'] ?? m['videoInfo'];
      final vs = (vi is Map ? vi['variants'] : null) ?? m['variants'];
      if (vs is List && vs.isNotEmpty) {
        final mp4 = vs
            .whereType<Map>()
            .where((v) => '${v['content_type'] ?? v['type'] ?? ''}'.contains('mp4') && (v['url'] ?? v['src']) != null)
            .toList()
          ..sort((a, b) => ((b['bitrate'] ?? 0) as num).compareTo((a['bitrate'] ?? 0) as num));
        if (mp4.isEmpty) return;
        vNo++;
        final tag = type == 'animated_gif' ? 'GIF' : 'Video';
        for (final v in mp4) {
          final u = (v['url'] ?? v['src']).toString();
          if (!seenUrls.add(u)) continue;
          final res = RegExp(r'/(\d+)x(\d+)/').firstMatch(u);
          final q = res != null ? '${min(int.parse(res.group(1)!), int.parse(res.group(2)!))}p' : 'MP4';
          qs.add(Quality('${directPrefix}mp4|$u', '$tag $vNo - $q (phone)'));
        }
      } else if (type == 'photo') {
        final u = (m['media_url_https'] ?? '').toString();
        if (u.isEmpty || !seenUrls.add(u)) return;
        pNo++;
        final ext = u.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
        final orig = u.contains('?') ? u : '$u?name=orig';
        qs.add(Quality('$directPrefix$ext|$orig', 'Photo $pNo (original)'));
      }
    }

    void fromTweet(dynamic t) {
      if (t is! Map) return;
      final md = t['mediaDetails'];
      if (md is List) md.forEach(fromMedia);
      if (t['video'] is Map && vNo == 0) fromMedia(t['video']);
    }

    fromTweet(data);
    fromTweet(data['quoted_tweet']);
    if (qs.isEmpty) return await _fx(id, url, dio);
    // Videos pehle, phir photos
    final ordered = [...qs.where((q) => !q.label.startsWith('Photo')), ...qs.where((q) => q.label.startsWith('Photo'))];
    qs
      ..clear()
      ..addAll(ordered);
    if (vNo > 0) qs.add(Quality(YtDlp.supported ? 'ytdlp:audio' : 'audio', YtDlp.supported ? 'MP3 Audio' : 'MP3 (server)'));
    final user = data['user'] is Map ? (data['user']['name'] ?? '').toString() : '';
    var text = (data['text'] ?? '').toString().replaceAll(RegExp(r'https://t\.co/\S+'), '').trim();
    if (text.length > 80) text = text.substring(0, 80);
    return VideoInfo(
      url: url,
      title: text.isEmpty ? 'X post $id' : text,
      thumbnail: thumb,
      uploader: user,
      duration: '',
      platform: 'X / Twitter',
      qualities: qs,
    );
  }

  /// Doosra raasta: fxtwitter API (sensitive / naye posts jahan syndication na chale)
  static Future<VideoInfo?> _fx(String id, String url, Dio dio) async {
    String? onlyLink;
    final res = await _fxInner(id, url, dio, (l) => onlyLink = l) ?? await _vx(id, url, dio);
    if (res == null && onlyLink != null) {
      throw ApiException('Is X post mein koi video ya photo nahi hai. Video wala hissa sirf ek bahar ka link hai '
          '($onlyLink), jo X ki video nahi. Aise links aksar spam / dhoka hote hain, ehtiyat karein.');
    }
    return res;
  }

  /// Teesra bina-login raasta: vxtwitter (fxtwitter jaisa, alag server)
  static Future<VideoInfo?> _vx(String id, String url, Dio dio) async {
    try {
      final r = await dio.get('https://api.vxtwitter.com/Twitter/status/$id');
      final t = r.data is Map ? r.data as Map : null;
      final media = t?['media_extended'];
      if (t == null || media is! List) return null;
      final qs = <Quality>[];
      var thumb = '';
      var v = 0, ph = 0;
      for (final m in media.whereType<Map>()) {
        final u = (m['url'] ?? '').toString();
        if (!u.startsWith('http')) continue;
        final type = (m['type'] ?? '').toString();
        if (thumb.isEmpty) thumb = (m['thumbnail_url'] ?? '').toString();
        if (type == 'video' || type == 'gif') {
          final sz = m['size'] is Map ? m['size'] as Map : const {};
          final w = (sz['width'] ?? 0) as num, h = (sz['height'] ?? 0) as num;
          qs.add(Quality('${directPrefix}mp4|$u',
              '${type == 'gif' ? 'GIF' : 'Video'} ${++v} - ${(w > 0 && h > 0) ? '${min(w, h).round()}p' : 'MP4'} (phone)'));
        } else if (type == 'image') {
          qs.add(Quality('$directPrefix${u.toLowerCase().contains('.png') ? 'png' : 'jpg'}|$u', 'Photo ${++ph} (original)'));
        }
      }
      if (qs.isEmpty) return null;
      var text = (t['text'] ?? '').toString().replaceAll(RegExp(r'https://t\.co/\S+'), '').trim();
      if (text.length > 80) text = text.substring(0, 80);
      return VideoInfo(
        url: url,
        title: text.isEmpty ? 'X post $id' : text,
        thumbnail: thumb,
        uploader: (t['user_name'] ?? '').toString(),
        duration: '',
        platform: 'X / Twitter',
        qualities: qs,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<VideoInfo?> _fxInner(String id, String url, Dio dio, void Function(String) linkOnly) async {
    try {
      final r = await dio.get('https://api.fxtwitter.com/status/$id');
      final t = (r.data is Map) ? (r.data as Map)['tweet'] : null;
      if (t is! Map) return null;
      final qs = <Quality>[];
      String thumb = '';
      void addFrom(Map tw) {
        final media = tw['media'];
        if (media is! Map) return;
        final vids = media['videos'];
        if (vids is List) {
          var n = 0;
          for (final v in vids) {
            if (v is! Map || v['url'] == null) continue;
            n++;
            if (thumb.isEmpty) thumb = (v['thumbnail_url'] ?? '').toString();
            final w = (v['width'] ?? 0) as num, h = (v['height'] ?? 0) as num;
            final q = (w > 0 && h > 0) ? '${min(w, h).round()}p' : 'MP4';
            final tag = v['type'] == 'gif' ? 'GIF' : 'Video';
            qs.add(Quality('${directPrefix}mp4|${v['url']}', '$tag $n - $q (phone)'));
          }
        }
        final photos = media['photos'];
        if (photos is List) {
          var n = 0;
          for (final p in photos) {
            if (p is! Map || p['url'] == null) continue;
            n++;
            if (thumb.isEmpty) thumb = p['url'].toString();
            final u = p['url'].toString();
            qs.add(Quality('$directPrefix${u.toLowerCase().contains('.png') ? 'png' : 'jpg'}|$u', 'Photo $n (original)'));
          }
        }
      }

      addFrom(t);
      if (t['quote'] is Map) addFrom(t['quote'] as Map);
      if (qs.isEmpty) {
        // Post mein media nahi, sirf link-card (video jaisi tasveer wala bahar ka link)
        final card = t['card'];
        final link = card is Map ? (card['url'] ?? '').toString() : '';
        final inText = RegExp(r'https?://\S+').firstMatch((t['text'] ?? '').toString())?.group(0) ?? '';
        final l = link.isNotEmpty ? link : inText;
        if (l.isNotEmpty) linkOnly(Uri.tryParse(l)?.host ?? l);
        return null;
      }
      var text = (t['text'] ?? '').toString().replaceAll(RegExp(r'https://t\.co/\S+'), '').trim();
      if (text.length > 80) text = text.substring(0, 80);
      final author = t['author'] is Map ? ((t['author'] as Map)['name'] ?? '').toString() : '';
      return VideoInfo(
        url: url,
        title: text.isEmpty ? 'X post $id' : text,
        thumbnail: thumb,
        uploader: author,
        duration: '',
        platform: 'X / Twitter',
        qualities: qs,
      );
    } catch (_) {
      return null;
    }
  }
}

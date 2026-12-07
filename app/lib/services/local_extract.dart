import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'api.dart';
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

  static Future<VideoInfo?> tryInfo(String url) async {
    try {
      if (isYouTube(url)) return await _youtube(url);
      if (isX(url)) return await _x(url);
    } catch (_) {}
    return null;
  }

  /// Instagram (public reels/posts) login ke baghair - yt-dlp fail ho to.
  static Future<VideoInfo?> instagram(String url, {Dio? via}) async {
    final code = RegExp(r'/(?:p|reel|reels|tv)/([^/?#]+)').firstMatch(url)?.group(1);
    if (code == null) return null;
    final dio = via ??
        Dio(BaseOptions(connectTimeout: const Duration(seconds: 25), receiveTimeout: const Duration(seconds: 40)));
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

    // 1) Public GraphQL (jo yt-dlp bhi use karta hai)
    try {
      final vars = Uri.encodeQueryComponent('{"shortcode":"$code"}');
      final r = await dio.get(
        'https://www.instagram.com/graphql/query/?doc_id=8845758582119845&variables=$vars',
        options: Options(headers: {'User-Agent': ua, 'X-IG-App-ID': '936619743392459', 'Referer': 'https://www.instagram.com/'}),
      );
      dynamic m;
      final body = r.data;
      if (body is Map) {
        final data = body['data'];
        if (data is Map) m = data['xdt_shortcode_media'];
      }
      if (m is Map) {
        user = ((m['owner'] as Map?)?['username'] ?? '').toString();
        final edges = (((m['edge_media_to_caption'] as Map?)?['edges']) as List?) ?? const [];
        if (edges.isNotEmpty) title = (((edges.first as Map)['node'] as Map?)?['text'] ?? '').toString();
        final side = ((m['edge_sidecar_to_children'] as Map?)?['edges']) as List?;
        if (side != null && side.isNotEmpty) {
          for (final e in side) {
            addNode((e as Map)['node']);
          }
        } else {
          addNode(m);
        }
      }
    } catch (_) {}

    // 2) Embed page
    if (qs.isEmpty) {
      try {
        final r = await dio.get<String>('https://www.instagram.com/p/$code/embed/captioned/',
            options: Options(responseType: ResponseType.plain, headers: {'User-Agent': ua}));
        final html = r.data ?? '';
        String unesc(String x) => x.replaceAll(r'\u0026', '&').replaceAll(r'\/', '/').replaceAll('&amp;', '&');
        for (final m in RegExp(r'"video_url\\?":\\?"([^"\\]+)').allMatches(html)) {
          final v = unesc(m.group(1)!);
          if (v.startsWith('http') && seen.add(v)) {
            vNo++;
            qs.add(Quality('${directPrefix}mp4|$v', 'Video $vNo (phone)'));
          }
        }
        if (qs.isEmpty) {
          final img = RegExp(r'class="EmbeddedMediaImage"[^>]*src="([^"]+)"').firstMatch(html)?.group(1);
          if (img != null) qs.add(Quality('${directPrefix}jpg|${unesc(img)}', 'Photo 1 (original)'));
        }
        thumb = thumb.isNotEmpty ? thumb : (RegExp(r'"display_url\\?":\\?"([^"\\]+)').firstMatch(html)?.group(1) ?? '');
        thumb = unesc(thumb);
      } catch (_) {}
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
      if (qs.isEmpty) return null;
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

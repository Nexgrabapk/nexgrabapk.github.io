import 'dart:math';

import 'package:dio/dio.dart';

import '../config.dart';
import 'api.dart';

/// X (Twitter) post bina account: FxTwitter aur VxTwitter ki public API.
///
/// Zaroori: in ko app ka ASLI naam batao. Pehle hum nakli Chrome ka naam bhejte the, aur VxTwitter browser jaise
/// har naam ko Cloudflare check (403) par bhej deta hai - is liye ye raasta kabhi chalta hi nahi tha.
class XPost {
  XPost._();

  static const ua = 'NexGrab/${AppConfig.appVersion} (+${AppConfig.website})';
  static const _direct = 'direct:'; // LocalExtract.directPrefix

  /// Pichli koshish mein har raaste ka jawab (error ke neeche dikhane ke liye)
  static String lastWhy = '';

  static bool hasVideo(VideoInfo i) => i.qualities.any((q) => q.id.startsWith('${_direct}mp4|'));

  /// Video wali post mil jaye to foran; sirf photo mile to baqi raaste bhi dekho (aksar video wahan hoti hai).
  static Future<VideoInfo?> fetch(String id, String url, {Dio? via, void Function(String host)? onlyLink}) async {
    final dio = via ??
        Dio(BaseOptions(connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 25)));
    final why = <String>[];
    VideoInfo? photo;
    final ways = <(String, String, VideoInfo? Function(Map))>[
      ('fx', 'https://api.fxtwitter.com/2/status/$id', (d) => fromFx(id, url, d, onlyLink: onlyLink)),
      ('vx', 'https://api.vxtwitter.com/i/status/$id', (d) => fromVx(id, url, d)),
      ('fx1', 'https://api.fxtwitter.com/i/status/$id', (d) => fromFx(id, url, d, onlyLink: onlyLink)),
    ];
    for (final (name, api, parse) in ways) {
      try {
        final r = await dio.get(api,
            options: Options(headers: {'User-Agent': ua, 'Accept': 'application/json'}, validateStatus: (_) => true));
        final d = r.data;
        if (d is! Map) {
          why.add('$name ${r.statusCode}');
          continue;
        }
        final i = parse(d);
        if (i != null && hasVideo(i)) {
          lastWhy = '';
          return i;
        }
        photo ??= i;
        why.add('$name ${i != null ? 'photo' : r.statusCode == 200 ? 'khaali' : r.statusCode}');
      } on DioException catch (e) {
        why.add('$name ${e.type == DioExceptionType.connectionTimeout || e.type == DioExceptionType.receiveTimeout ? 'timeout' : 'rabta nahi'}');
      } catch (_) {
        why.add('$name ?');
      }
    }
    lastWhy = why.join(', ');
    return photo;
  }

  static num _n(dynamic v) => v is num ? v : 0;

  static String _res(num w, num h) => (w > 0 && h > 0) ? '${min(w, h).round()}p' : 'MP4';

  static Quality _photo(String u, int n) =>
      Quality('$_direct${u.toLowerCase().contains('.png') ? 'png' : 'jpg'}|$u', 'Photo $n (original)');

  static VideoInfo? _info(String id, String url, List<Quality> qs, String text, String thumb, String user) {
    if (qs.isEmpty) return null;
    var t = Api.whole(text).replaceAll(RegExp(r'https://t\.co/\S+'), '').trim();
    if (t.length > 80) t = Api.whole(t.substring(0, 80));
    return VideoInfo(
      url: url,
      title: t.isEmpty ? 'X post $id' : t,
      thumbnail: thumb,
      uploader: user,
      duration: '',
      platform: 'X / Twitter',
      qualities: qs,
    );
  }

  /// FxTwitter: naya (v2, "status") aur purana (v1, "tweet") dono jawab
  static VideoInfo? fromFx(String id, String url, Map d, {void Function(String host)? onlyLink}) {
    final t = d['status'] ?? d['tweet'];
    if (t is! Map || t['type'] == 'tombstone') return null;
    final vids = <Quality>[], pics = <Quality>[];
    var thumb = '';
    void add(Map tw) {
      final media = tw['media'];
      if (media is! Map) return;
      for (final v in (media['videos'] is List ? media['videos'] as List : const []).whereType<Map>()) {
        final u = '${v['url'] ?? ''}';
        if (!u.startsWith('http')) continue;
        if (thumb.isEmpty) thumb = '${v['thumbnail_url'] ?? ''}';
        vids.add(Quality('${_direct}mp4|$u',
            '${v['type'] == 'gif' ? 'GIF' : 'Video'} ${vids.length + 1} - ${_res(_n(v['width']), _n(v['height']))} (phone)'));
      }
      for (final p in (media['photos'] is List ? media['photos'] as List : const []).whereType<Map>()) {
        final u = '${p['url'] ?? ''}';
        if (!u.startsWith('http')) continue;
        if (thumb.isEmpty) thumb = u;
        pics.add(_photo(u, pics.length + 1));
      }
    }

    add(t);
    if (t['quote'] is Map) add(t['quote'] as Map);
    if (vids.isEmpty && pics.isEmpty) {
      // Post mein media nahi, sirf link-card (video jaisi tasveer wala bahar ka link)
      final card = t['card'];
      final link = card is Map ? '${card['url'] ?? ''}' : '';
      final l = link.isNotEmpty ? link : RegExp(r'https?://\S+').firstMatch('${t['text'] ?? ''}')?.group(0) ?? '';
      if (l.isNotEmpty) onlyLink?.call(Uri.tryParse(l)?.host ?? l);
      return null;
    }
    final a = t['author'];
    return _info(id, url, [...vids, ...pics], '${t['text'] ?? ''}', thumb, a is Map ? '${a['name'] ?? ''}' : '');
  }

  static VideoInfo? fromVx(String id, String url, Map d) {
    final vids = <Quality>[], pics = <Quality>[];
    var thumb = '';
    void add(Map tw) {
      for (final m in (tw['media_extended'] is List ? tw['media_extended'] as List : const []).whereType<Map>()) {
        final u = '${m['url'] ?? ''}';
        if (!u.startsWith('http')) continue;
        if (thumb.isEmpty) thumb = '${m['thumbnail_url'] ?? ''}';
        if (m['type'] == 'video' || m['type'] == 'gif') {
          final s = m['size'] is Map ? m['size'] as Map : const {};
          vids.add(Quality('${_direct}mp4|$u',
              '${m['type'] == 'gif' ? 'GIF' : 'Video'} ${vids.length + 1} - ${_res(_n(s['width']), _n(s['height']))} (phone)'));
        } else if (m['type'] == 'image') {
          pics.add(_photo(u, pics.length + 1));
        }
      }
    }

    add(d);
    if (d['qrt'] is Map) add(d['qrt'] as Map);
    return _info(id, url, [...vids, ...pics], '${d['text'] ?? ''}', thumb, '${d['user_name'] ?? ''}');
  }
}

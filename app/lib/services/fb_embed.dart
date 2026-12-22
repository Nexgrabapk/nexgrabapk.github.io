import 'dart:convert';

import 'package:dio/dio.dart';

import 'api.dart';

/// Facebook public video bina account: Facebook ka apna "embed" player (jo doosri websites par lagta hai).
/// Is page par sirf wohi ek video hoti hai, is liye ghalat video aane ka khatra nahi. Koi cookie nahi jati.
class FbEmbed {
  FbEmbed._();

  static const _ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/131.0.0.0 Safari/537.36';

  static bool isFb(String u) {
    final h = (Uri.tryParse(u)?.host ?? '').toLowerCase();
    return h == 'fb.watch' || h == 'facebook.com' || h.endsWith('.facebook.com');
  }

  /// Facebook login page par bheje to asal link "next" mein hota hai
  static String canonical(Uri u) {
    final next = u.queryParameters['next'];
    if (u.path.startsWith('/login') && next != null) return next;
    return u.toString();
  }

  static Future<VideoInfo?> fetch(String url) async {
    final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 25)));
    final o = Options(responseType: ResponseType.plain, validateStatus: (_) => true,
        headers: {'User-Agent': _ua, 'Accept-Language': 'en-US,en;q=0.9'});
    var real = url;
    if (RegExp(r'fb\.watch|/share/').hasMatch(url)) {
      real = canonical((await dio.get<String>(url, options: o)).realUri);
    }
    final r = await dio.get<String>('https://www.facebook.com/plugins/video.php',
        queryParameters: {'href': real, 'show_text': '0'}, options: o);
    return parse(url, r.data ?? '');
  }

  static VideoInfo? parse(String url, String html) {
    String? find(List<String> keys) {
      for (final k in keys) {
        final m = RegExp('"?$k"?\\s*:\\s*("https?:(?:[^"\\\\]|\\\\.)+")').firstMatch(html);
        if (m == null) continue;
        try {
          return (jsonDecode(m.group(1)!) as String).replaceAll('&amp;', '&');
        } catch (_) {}
      }
      return null;
    }

    final hd = find(['browser_native_hd_url', 'playable_url_quality_hd', 'hd_src_no_ratelimit', 'hd_src']);
    final sd = find(['browser_native_sd_url', 'playable_url', 'sd_src_no_ratelimit', 'sd_src']);
    final qs = [
      if (hd != null) Quality('direct:mp4|$hd', 'HD (MP4)'),
      if (sd != null && sd != hd) Quality('direct:mp4|$sd', 'SD (MP4)'),
    ];
    if (qs.isEmpty) return null;
    var title = RegExp(r'<title[^>]*>([^<]*)</title>').firstMatch(html)?.group(1)?.trim() ?? '';
    title = title.replaceAll('&amp;', '&').replaceAll('&quot;', '"').replaceAll('&#039;', "'");
    return VideoInfo(
      url: url,
      title: title.isEmpty || title == 'Facebook' ? 'Facebook video' : title,
      thumbnail: '',
      uploader: '',
      duration: '',
      platform: 'Facebook',
      qualities: qs,
    );
  }
}

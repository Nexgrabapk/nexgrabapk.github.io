import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import '../config.dart';
import 'bg.dart';
import 'fb_embed.dart';
import 'local_extract.dart';
import 'page_web.dart';
import 'settings.dart';
import 'tor.dart';
import 'x_post.dart';
import 'ytdlp.dart';

class Quality {
  final String id; // best, 1080, 720, 480, 360, audio
  final String label;
  final String? size;
  const Quality(this.id, this.label, [this.size]);
}

class VideoInfo {
  final String url;
  final String title;
  final String thumbnail;
  final String uploader;
  final String duration;
  final String platform;
  final List<Quality> qualities;
  final bool direct;

  VideoInfo({
    required this.url,
    required this.title,
    required this.thumbnail,
    required this.uploader,
    required this.duration,
    required this.platform,
    required this.qualities,
    this.direct = false,
  });
}

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

class Api {
  /// Aadha kata hua emoji / kharab harf (screen par "�" dikhta tha) hatao
  static String whole(String s) =>
      s.replaceAll(RegExp(r'[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]|\uFFFD'), '');

  Api._();

  static final Dio dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 25),
    receiveTimeout: const Duration(seconds: 90),
    headers: {'User-Agent': 'NexGrab-Android'},
  ));

  static const _mediaExt = [
    '.mp4', '.mkv', '.webm', '.mp3', '.m4a', '.mov', '.avi', '.3gp', '.wav', '.aac', '.flac', '.ogg',
    '.m4v', '.flv', '.f4v', '.wmv', '.asf', '.mpg', '.mpeg', '.mpe', '.ogv', '.vob', '.divx', '.rmvb', '.rm', '.ts', '.m2ts', '.mts', '.3g2',
    '.jpg', '.jpeg', '.png', '.gif', '.webp', '.pdf', '.zip', '.rar', '.7z', '.apk', '.exe',
    '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx', '.txt', '.csv', '.iso',
  ];

  /// Text mein se pehla http(s) link nikalta hai (share text mein aksar extra text hota hai).
  static String? extractUrl(String text) {
    final m = RegExp(r'https?://[^\s<>"]+').firstMatch(text);
    return m?.group(0);
  }

  static String platformOf(String url) {
    final u = url.toLowerCase();
    if (u.contains('youtube.com') || u.contains('youtu.be')) return 'YouTube';
    if (u.contains('instagram.com')) return 'Instagram';
    if (u.contains('t.me/') || u.contains('telegram.me')) return 'Telegram';
    if (u.contains('facebook.com') || u.contains('fb.watch')) return 'Facebook';
    if (u.contains('tiktok.com')) return 'TikTok';
    if (u.contains('twitter.com') || u.contains('x.com')) return 'X / Twitter';
    if (u.contains('pinterest.')) return 'Pinterest';
    if (u.contains('dailymotion.')) return 'Dailymotion';
    if (u.contains('vimeo.com')) return 'Vimeo';
    if (u.contains('snapchat.com')) return 'Snapchat';
    if (u.contains('reddit.com') || u.contains('redd.it')) return 'Reddit';
    return 'Web';
  }

  /// .onion (Tor) links phone se seedha nahi khulte, server Tor se laata hai.
  static bool isOnion(String url) =>
      (Uri.tryParse(url)?.host.toLowerCase() ?? '').endsWith('.onion');

  /// Android par app ka apna Tor hai; PC par .onion server ke Tor se.
  static bool get hasOwnTor => Platform.isAndroid || Platform.isWindows;

  /// Pakistan mein khuli login wali sites: Tor par ye captcha / login maangti hain, is liye seedha net
  static bool noTor(String url) => _account(url) || _on(url, const ['snapchat.com', 'sc-cdn.net', 'reddit.com', 'redd.it', 'redditmedia.com', 'pinterest.com', 'pinimg.com', 'pin.it']);

  static bool _on(String url, List<String> l) {
    final h = (Uri.tryParse(url)?.host ?? '').toLowerCase();
    return l.any((d) => h == d || h.endsWith('.$d'));
  }

  /// In ke apne raaste hain: page parhne wala aam tareeqa in par nahi chalta
  static bool _account(String url) {
    final h = (Uri.tryParse(url)?.host ?? '').toLowerCase();
    return const ['instagram.com', 'cdninstagram.com', 'facebook.com', 'fbcdn.net', 'fb.watch', 'threads.net',
      'youtube.com', 'youtu.be', 'googlevideo.com', 'x.com', 'twitter.com', 'twimg.com', 'tiktok.com', 'tiktokcdn.com']
        .any((d) => h == d || h.endsWith('.$d'));
  }

  static bool isDirect(String url) {
    if (isOnion(url) && !hasOwnTor) return false;
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    return _mediaExt.any(path.endsWith);
  }

  static String _err(Object e) {
    if (e is DioException) {
      final data = e.response?.data;
      if (data is Map && data['detail'] != null) return data['detail'].toString();
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.receiveTimeout:
          return 'Server jawab nahi de raha (timeout). Thori der baad try karein.';
        case DioExceptionType.connectionError:
          return 'Internet ya server se connection nahi ho saka.';
        default:
          final code = e.response?.statusCode;
          if (code == 502 || code == 503 || code == 504) {
            return 'NexGrab server abhi band hai. (Yeh sirf extra quality / MP3 ke liye chahiye.)';
          }
          if (code != null) return 'Server error ($code)';
      }
    }
    return e.toString();
  }

  /// Koi bhi file seedha (server ke baghair) download karne ke liye.
  static VideoInfo directInfo(String url, {String? name, String thumbnail = '', String platform = 'Direct file'}) {
    final segs = Uri.tryParse(url)?.pathSegments ?? const <String>[];
    var fromUrl = segs.isNotEmpty && segs.last.isNotEmpty ? segs.last : 'file';
    try {
      fromUrl = Uri.decodeComponent(fromUrl);
    } catch (_) {}
    var title = (name ?? '').trim();
    if (title.isEmpty) title = fromUrl;
    return VideoInfo(
      url: url,
      title: title,
      thumbnail: thumbnail,
      uploader: '',
      duration: '',
      platform: platform,
      qualities: const [Quality('original', 'Original file')],
      direct: true,
    );
  }

  /// Grab karte waqt abhi kya ho raha hai (screen par dikhane ke liye)
  static final status = ValueNotifier<String>('');

  static Future<VideoInfo> fetchInfo(String url) async {
    status.value = 'Video ki details nikal raha hoon...';
    // Doosri app kholne par bhi talaash na ruke (Android background mein app jama kar deta hai)
    Bg.hold(true);
    try {
      return await _fetchInfo(url);
    } finally {
      Bg.hold(false);
    }
  }

  static Future<VideoInfo> _fetchInfo(String url) async {
    if (isDirect(url)) return directInfo(url);
    final social = noTor(url); // Instagram / FB / X / YouTube: kabhi Tor nahi (account / IP ki hifazat)
    // Pehle phone par khud (server ki zaroorat nahi). Instagram: aap ke account se.
    if (LocalExtract.isInstagram(url)) status.value = 'Instagram se (bina login, public)...';
    final local = await LocalExtract.tryInfo(url).timeout(const Duration(seconds: 75), onTimeout: () => null);
    if (local != null) return local;
    var igAcc = '';
    // Telegram band ho to Tor se
    if (LocalExtract.isTelegram(url) && Tor.I.supported && await Tor.I.ensure(timeout: const Duration(minutes: 5))) {
      try {
        final t = await LocalExtract.telegram(url, via: Tor.I.dio());
        if (t != null) return t;
      } catch (_) {}
    }
    // Site ka page khud parho: pehle seedhe code se, phir chhupe browser mein
    Future<VideoInfo?> readPage(bool viaTor) async {
      status.value = 'Page khud parh raha hoon...';
      try {
        final pm = await LocalExtract.pageMedia(url, via: viaTor && await Tor.I.ensure(timeout: const Duration(minutes: 5)) ? Tor.I.dio() : null);
        if (pm != null) return pm;
      } on DioException catch (e) {
        // Seedhe net se site khulti hi nahi (band site): browser bhi nahi khol payega, foran Tor ki baari
        if (!viaTor && e.response == null) return null;
      } catch (_) {}
      status.value = 'Page ko browser mein khol kar video dhoond raha hoon...';
      try {
        // Pehle dekho link seedhi file to nahi (zip, apk...): browser sirf web page ke liye
        final f = await _probeFile(url);
        if (f != null) return f;
        return await PageWeb.turn(() => PageWeb.info(url).timeout(const Duration(seconds: 45), onTimeout: () => null));
      } catch (_) {}
      return null;
    }

    var pageRead = false;
    // Phone ke andar yt-dlp (server ki zaroorat nahi) - 1000+ sites
    String? ytErr;
    if (YtDlp.supported) {
      final onion = isOnion(url);
      // Tor on ho to sab Tor se (mulk mein band sites bhi khulti hain)
      final wantTor = onion || (Tor.I.isOn && !noTor(url));
      if (!wantTor) {
        status.value = 'yt-dlp se dhoond raha hoon...';
        try {
          // YouTube: doosri koshish (challenge wali) phone par lambi ho sakti hai - us ko poora waqt
          final yt = RegExp(r'youtube\.com|youtu\.be').hasMatch(url);
          if (FbEmbed.isFb(url)) {
            // Facebook: dono bina-login raaste pehle. Aap ka account sirf tab jab dono na chalein (private video).
            try {
              return YtDlp.toInfo(url, await YtDlp.rawInfo(url, noAccount: true).timeout(const Duration(seconds: 90)));
            } catch (_) {}
            status.value = 'Facebook ke public player se (bina login)...';
            try {
              final fb = await FbEmbed.fetch(url).timeout(const Duration(seconds: 45));
              if (fb != null) return fb;
            } catch (_) {}
            status.value = 'yt-dlp se dhoond raha hoon...';
          }
          return YtDlp.toInfo(url, await YtDlp.rawInfo(url).timeout(Duration(seconds: yt ? 240 : 120)));
        } on TimeoutException {
          ytErr = 'Bahut der lag gayi - net check karein aur dobara try karein';
        } catch (e) {
          ytErr = e.toString().replaceFirst('Exception: ', '');
        }
      }
      // Instagram: bina login sab raaste fail -> ab aap ka account (private / pabandi wali reel).
      // Account kam se kam istemal ho taake Instagram login khatam na kare.
      if (ytErr != null && LocalExtract.isInstagram(url)) {
        status.value = 'Instagram: aap ke account se (private / pabandi wali reel)...';
        final ig = await LocalExtract.instagram(url, account: true).timeout(const Duration(seconds: 45), onTimeout: () => null);
        if (ig != null) return ig;
        igAcc = LocalExtract.lastIgError;
      }
      // Tor se PEHLE page khud parho (seedhe net se): aksar video wahin hoti hai, Tor ka lamba intezar bachta hai
      if (!wantTor && ytErr != null && !_account(url)) {
        pageRead = true;
        final p = await readPage(false);
        if (p != null) return p;
      }
      // .onion, ya mulk mein band video: Tor se dobara (social sites kabhi nahi; Tor ka intezar hadd mein)
      if (wantTor || (ytErr != null && !social && (YtDlp.isBlockedError(ytErr) || YtDlp.maybeBlockedPage(ytErr)))) {
        status.value = 'Tor chala raha hoon (band site)...';
        // Band site: Tor ko poora waqt do (bridges ke saath mobile data par 90 sec kam padta tha)
        if (await Tor.I.ensure(timeout: const Duration(minutes: 5))) {
          try {
            return YtDlp.toInfo(url, await YtDlp.rawInfo(url, proxy: Tor.I.proxyUrl), viaTor: true);
          } catch (e) {
            ytErr = e.toString().replaceFirst('Exception: ', '');
          }
        } else if (onion) {
          throw ApiException('.onion link ke liye Tor start nahi ho saka. Settings mein Tor on kar ke dobara try karein.');
        }
      }
    }
    // yt-dlp ka us site wala hissa toot gaya ho (site ne page badla): page khud parh kar video dhoondo
    if (!_account(url)) {
      final viaTor = Tor.I.supported && !social &&
          (Tor.I.isOn || isOnion(url) || (ytErr != null && (YtDlp.isBlockedError(ytErr) || YtDlp.maybeBlockedPage(ytErr))));
      if (viaTor || !pageRead) {
        final p = await readPage(viaTor);
        if (p != null) return p;
      }
    }
    // Universal: link kisi bhi file ka ho (zip, apk, pdf, video...) to asli naam/type ke saath seedha
    final file = await _probeFile(url);
    if (file != null) return file;
    status.value = 'Server se koshish...';
    try {
      final r = await dio.get('${Settings.server}/api/info', queryParameters: {'url': url});
      final d = r.data is Map ? r.data as Map : <String, dynamic>{};
      final qs = <Quality>[];
      final list = d['qualities'];
      if (list is List) {
        for (final q in list) {
          if (q is Map) {
            qs.add(Quality(
              q['id'].toString(),
              (q['label'] ?? q['id']).toString(),
              q['size']?.toString(),
            ));
          }
        }
      }
      if (qs.isEmpty) {
        qs.addAll(const [Quality('best', 'Best'), Quality('audio', 'MP3 Audio')]);
      }
      return VideoInfo(
        url: url,
        title: (d['title'] ?? 'Video').toString(),
        thumbnail: (d['thumbnail'] ?? '').toString(),
        uploader: (d['uploader'] ?? '').toString(),
        duration: (d['duration'] ?? '').toString(),
        platform: (d['platform'] ?? platformOf(url)).toString(),
        qualities: qs,
      );
    } catch (e) {
      // Server band ho to phone wale yt-dlp ka asal error dikhao
      if (ytErr != null && LocalExtract.isInstagram(url) && ytErr.toLowerCase().contains('login') &&
          (await Bg.cookies('https://www.instagram.com/')).contains('sessionid=')) {
        throw ApiException('Account connected hai, lekin Instagram ne ye post nahi di. Shayad account private hai '
            '(jise aap follow nahi karte) ya post hata di gayi. Dobara login karne ki zaroorat nahi.');
      }
      if (ytErr != null && LocalExtract.isInstagram(url) &&
          (await Bg.cookies('https://www.instagram.com/')).contains('sessionid=')) {
        throw ApiException('$ytErr\n\nAccount ke saath bhi nahi mili. '
            'Instagram ka jawab: ${igAcc.isEmpty ? '-' : igAcc}');
      }
      if (ytErr != null && LocalExtract.isX(url) && XPost.lastWhy.isNotEmpty) {
        throw ApiException('$ytErr\n[${XPost.lastWhy}]');
      }
      if (ytErr != null) throw ApiException(ytErr);
      throw ApiException(_err(e));
    }
  }

  static Future<VideoInfo?> _probeFile(String url) async {
    try {
      final r = await dio.get<ResponseBody>(
        url,
        options: Options(
          responseType: ResponseType.stream,
          headers: {'Range': 'bytes=0-0'},
          receiveTimeout: const Duration(seconds: 12),
          validateStatus: (s) => s != null && s < 400,
        ),
      );
      try {
        await r.data?.stream.drain<void>();
      } catch (_) {}
      final ct = (r.headers.value('content-type') ?? '').toLowerCase();
      if (ct.isEmpty || ct.contains('text/html') || ct.contains('json') || ct.contains('xml')) return null;
      String? name;
      final cd = r.headers.value('content-disposition');
      if (cd != null) {
        final star = RegExp(r"filename\*\s*=\s*(?:UTF-8|utf-8)''([^;]+)").firstMatch(cd);
        final plain = RegExp(r'filename\s*=\s*"?([^";]+)"?').firstMatch(cd);
        try {
          name = star != null ? Uri.decodeComponent(star.group(1)!.trim()) : plain?.group(1)?.trim();
        } catch (_) {}
      }
      final type = ct.startsWith('image/') ? 'Image' : (ct.startsWith('video/') ? 'Video' : (ct.startsWith('audio/') ? 'Audio' : 'File'));
      return directInfo(url, name: name, platform: type);
    } catch (_) {
      return null;
    }
  }

  /// Woh link jahan se file download hogi.
  static String downloadUrl(String url, String quality) {
    if (quality.startsWith(LocalExtract.directPrefix)) {
      final rest = quality.substring(LocalExtract.directPrefix.length);
      final bar = rest.indexOf('|');
      return bar >= 0 ? rest.substring(bar + 1) : rest;
    }
    if (quality == 'original' && (!isOnion(url) || hasOwnTor)) return url;
    final q = Uri.encodeQueryComponent(url);
    return '${Settings.server}/api/download?url=$q&q=$quality';
  }

  static Future<bool> ping() async {
    try {
      final r = await dio.get('${Settings.server}/',
          options: Options(receiveTimeout: const Duration(seconds: 20)));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// GitHub Releases se latest version:
  /// {"version":"1.0.2","apk_url":"...","notes":"..."}
  static Future<Map<String, dynamic>?> latestVersion() async {
    try {
      final r = await dio.get(
        'https://api.github.com/repos/${AppConfig.githubRepo}/releases/latest',
        options: Options(headers: {'Accept': 'application/vnd.github+json'}),
      );
      final d = r.data;
      if (d is! Map) return null;
      final tag = (d['tag_name'] ?? '').toString().replaceFirst(RegExp(r'^v'), '');
      String apk = '';
      String fallback = '';
      String exe = '';
      final assets = d['assets'];
      if (assets is List) {
        for (final a in assets) {
          if (a is! Map) continue;
          final name = (a['name'] ?? '').toString().toLowerCase();
          final url = (a['browser_download_url'] ?? '').toString();
          if (name.endsWith('.exe')) exe = url;
          if (!name.endsWith('.apk')) continue;
          if (name.contains('arm64')) apk = url;
          if (!name.contains('arm') && !name.contains('x86')) fallback = url;
        }
      }
      // Universal APK har phone par chalti hai; arm64 wali choti hai.
      final url = fallback.isNotEmpty ? fallback : apk;
      return {
        'version': tag,
        'apk_url': url,
        'exe_url': exe,
        'notes': (d['body'] ?? '').toString(),
      };
    } catch (_) {
      return null;
    }
  }

  static String errorText(Object e) => _err(e);
}

/// "1.0.10" > "1.0.9"
bool isNewer(String remote, String local) {
  List<int> p(String v) =>
      v.split(RegExp(r'[.+-]')).map((e) => int.tryParse(e) ?? 0).toList();
  final a = p(remote), b = p(local);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

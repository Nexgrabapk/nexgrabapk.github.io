import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'api.dart';
import 'jsc_web.dart';
import 'ytdlp_desktop.dart';

/// Phone ke andar wala yt-dlp (Android). Server ke baghair 1000+ sites.
class YtDlp {
  YtDlp._();
  static const _ch = MethodChannel('nexgrab/ytdlp');
  static final Map<String, void Function(double p, String stage)> _progress = {};
  /// yt-dlp line se file ka kul size (bytes), id ke hisaab se
  /// Har download ki aakhri yt-dlp line (UI mein haal dikhane ke liye)
  static final Map<String, String> lines = {};
  static final Map<String, int> sizes = {};

  static int _parseSize(String line) {
    final m = RegExp(r'of\s*~?\s*([\d.]+)\s*(KiB|MiB|GiB|B)').firstMatch(line);
    if (m == null) return 0;
    final v = double.tryParse(m.group(1)!) ?? 0;
    const mul = {'B': 1, 'KiB': 1024, 'MiB': 1048576, 'GiB': 1073741824};
    return (v * mul[m.group(2)]!).round();
  }
  static bool _wired = false;

  static bool get supported => Platform.isAndroid || Platform.isWindows;

  static void _wire() {
    if (_wired) return;
    _wired = true;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'progress' && call.arguments is Map) {
        final a = call.arguments as Map;
        final line = (a['line'] ?? '').toString();
        // % khud line se: library ki regex sirf "ETA 00:12" wali line pakadti hai, jabke kai tukre
        // ek saath aane par yt-dlp "ETA Unknown" likhta hai -> pehle 0% par atka dikhta tha
        final m = RegExp(r'\[download\]\s+(\d+(?:\.\d+)?)%').firstMatch(line);
        final lib = (a['p'] as num?)?.toDouble() ?? 0;
        final p = m != null ? (double.tryParse(m.group(1)!) ?? lib) : lib;
        final stage = (a['stage'] ?? 'download').toString();
        final sz = _parseSize(line);
        // Asal haal (0% par bhi pata chale ke kya ho raha hai): "[facebook] Extracting...", "[download] Destination..."
        final t = line.trim();
        if (t.isNotEmpty && m == null) lines[a['id'].toString()] = t.length > 90 ? '${t.substring(0, 90)}…' : t;
        if (sz > 0) sizes[a['id'].toString()] = sz;
        // yt-dlp 0-100 deta hai, converter 0-100 bhi
        _progress[a['id']]?.call(p.clamp(0, 100) / 100, stage);
      }
    });
  }

  static const _geoWords = ['geo', 'country', 'region', 'location', 'blocked', '403', 'not available in your'];
  static bool isGeoError(String e) {
    final l = e.toLowerCase();
    return _geoWords.any(l.contains);
  }

  /// Mulk mein band site / connection kat gaya -> Tor se dobara
  /// Mulk mein band site: provider asal page ki jagah apna "blocked" page deta hai -> yt-dlp ko video nahi milti
  static bool maybeBlockedPage(String e) {
    final l = e.toLowerCase();
    return const ['no video formats found', 'unable to extract', 'keyerror'].any(l.contains);
  }

  static bool isBlockedError(String e) {
    final l = e.toLowerCase();
    return isGeoError(e) ||
        const ['rabta nahi', 'unable to download', 'connection', 'timed out', 'reset', 'refused', 'ssl', 'resolve', 'network', 'errno']
            .any(l.contains);
  }

  static bool _ytRetry(String url, Object e) =>
      // YouTube: pehli (tez, bina challenge) koshish kisi bhi wajah se na chale to doosri koshish
      RegExp(r'youtube\.com|youtu\.be').hasMatch(url) ||
      // Baqi sites: sirf jab site ne khud login / private kaha - tab aap ka account (agar app ke browser mein login ho)
      (Platform.isAndroid && RegExp(r'log ?in|sign in|private|cookies|authenticat|permission', caseSensitive: false).hasMatch('$e'));

  /// YouTube 403 / bot-check: doosre YouTube player clients se ek dafa dobara (purani app wala hal)
  static Future<Map<String, dynamic>> rawInfo(String url, {String? proxy, bool noAccount = false}) async {
    // Wohi link thori der mein dobara (cancel kar ke phir Grab): pichli maloomat - YouTube ko dobara nahi chherte
    // (baar baar poochne par YouTube "bot" samajh kar rok deta hai)
    final c = _infoJson[_ik(url, proxy)];
    if (c != null && DateTime.now().difference(c.$2) < const Duration(minutes: 30)) {
      try {
        final j = jsonDecode(c.$1);
        if (j is Map<String, dynamic>) return j;
      } catch (_) {}
    }
    try {
      return await _rawInfo(url, proxy: proxy);
    } catch (e) {
      if (noAccount || !_ytRetry(url, e)) rethrow;
      return _rawInfo(url, proxy: proxy, alt: true);
    }
  }

  /// Grab ki maloomat (JSON) yaad rakho: download ise dobara istemal kare (--load-info-json).
  /// Is se YouTube ka JavaScript challenge sirf Grab par ek dafa hal hota hai, download foran shuru.
  static final Map<String, (String, DateTime)> _infoJson = {};
  /// Stream ka referer (extension ne jis player se pakdi) - download bhi isi ke saath
  static final Map<String, String> referers = {};
  static final Set<String> _stopped = {}; // user ne roka/pause kiya: dobara koshish nahi
  static String _ik(String url, String? proxy) => '$url|${proxy != null && proxy.isNotEmpty}';

  static Future<Map<String, dynamic>> _rawInfo(String url, {String? proxy, bool alt = false}) async {
    _wire();
    try {
      final s = Platform.isWindows
          ? await DesktopYtDlp.info(url, proxy: proxy, alt: alt).catchError((e) => throw PlatformException(code: 'x', message: '$e'.replaceFirst('Exception: ', '')))
          : await _ch.invokeMethod<String>('info', {'url': url, 'proxy': proxy, 'alt': alt, 'jsc': await JscWeb.arg()});
      final j = jsonDecode(s ?? '{}');
      if (j is Map<String, dynamic>) {
        if (j['_type'] == 'playlist' && j['entries'] is List && (j['entries'] as List).isNotEmpty) {
          final first = (j['entries'] as List).firstWhere((e) => e is Map, orElse: () => null);
          if (first is Map<String, dynamic>) {
            _infoJson[_ik(url, proxy)] = (jsonEncode(first), DateTime.now());
            return first;
          }
        }
        if (s != null) _infoJson[_ik(url, proxy)] = (s, DateTime.now());
        return j;
      }
      throw Exception('Video ki details nahi mili');
    } on PlatformException catch (e) {
      throw Exception(nice(e.message ?? 'Video nahi mili'));
    }
  }

  /// YouTube link ke saath playlist / mix hai?
  static bool hasList(String url) {
    final u = Uri.tryParse(url);
    return u != null && RegExp(r'(^|\.)(youtube\.com|youtu\.be)$').hasMatch(u.host) && (u.queryParameters['list'] ?? '').isNotEmpty;
  }

  /// Sirf playlist ka page (koi ek video nahi)
  static bool isListPage(String url) => hasList(url) && Uri.parse(url).path.startsWith('/playlist');

  /// Mix (RD...) YouTube khud banata hai aur khatam nahi hota
  static bool isMix(String url) => hasList(url) && Uri.parse(url).queryParameters['list']!.startsWith('RD');

  /// Playlist ke saare videos: (naam, link). Ek hi halki request - har video ka page nahi kholta.
  static Future<(String, List<(String, String)>)> playlist(String url) async {
    _wire();
    final max = isMix(url) ? 50 : 500;
    try {
      final s = Platform.isWindows
          ? await DesktopYtDlp.info(url, list: max).catchError((e) => throw PlatformException(code: 'x', message: '$e'.replaceFirst('Exception: ', '')))
          : await _ch.invokeMethod<String>('info', {'url': url, 'list': max});
      final r = parseList(jsonDecode(s ?? '{}'));
      if (r.$2.isEmpty) throw Exception('Is playlist mein koi video nahi mili (private ho sakti hai)');
      return r;
    } on PlatformException catch (e) {
      throw Exception(nice(e.message ?? 'Playlist nahi mili'));
    }
  }

  static (String, List<(String, String)>) parseList(dynamic j) {
    if (j is! Map) return ('', const []);
    final out = <String, String>{};
    for (final e in j['entries'] is List ? j['entries'] as List : const []) {
      if (e is! Map) continue;
      final id = '${e['id'] ?? ''}', t = '${e['title'] ?? ''}';
      if (!RegExp(r'^[\w-]{11}$').hasMatch(id) || RegExp(r'^\[(Private|Deleted) video\]$').hasMatch(t)) continue;
      out.putIfAbsent('https://www.youtube.com/watch?v=$id', () => t);
    }
    return ('${j['title'] ?? 'Playlist'}', [for (final e in out.entries) (e.value, e.key)]);
  }

  static bool isBotBlock(Object e) => '$e'.contains('YouTube ne thori der');

  static String nice(String raw) {
    // Har extractor error ke peeche yt-dlp apna lamba note lagata hai ("...Confirm you are on the latest version") -
    // us note se pehle "YouTube ne roka" samajh liya jata tha, chahe site koi bhi ho
    final m = raw.replaceAll(RegExp(r';?\s*please report this issue on[\s\S]*', caseSensitive: false), '').trim();
    final l = m.toLowerCase();
    // yt-dlp ki asal wajah (chhoti) bhi saath - taake pata chale kya hua
    var why = m.split('\n').map((x) => x.trim()).firstWhere((x) => x.isNotEmpty, orElse: () => '');
    why = why.replaceFirst(RegExp(r'^\[[^\]]+\]\s*[\w-]+:\s*'), '');
    if (why.length > 110) why = '${why.substring(0, 110)}…';
    final tail = why.isEmpty ? '' : '\n($why)';
    if (l.contains('not a bot')) {
      return 'YouTube ne thori der ke liye is net (IP) ko rok diya hai. Mobile data / hotspot se try karein, ya kuch der baad dobara. Baar baar dabane se rok lambi ho sakti hai.';
    }
    if (l.contains('[twitter]') && l.contains('no video could be found')) {
      return 'X ne is post ki video bina account nahi di. Aksar ye 18+ (sensitive) post hoti hai: X aisi media sirf '
          'login walon ko dikhata hai. Public post ho to thori der baad dobara try karein.$tail';
    }
    final http = RegExp(r'http error (\d{3})').firstMatch(l)?.group(1);
    if (http != null) {
      return http == '404' || http == '410'
          ? 'Ye post ab maujood nahi (HTTP $http). Link check karein.$tail'
          : 'Site ne app ki request qubool nahi ki (HTTP $http). NexGrab ke Browser tab mein ye page khol kar video chalayein, wahan se download ho sakti hai.$tail';
    }
    if (l.contains('unsupported url')) return 'Is link mein video nahi mili (site support nahi ya page par video nahi).';
    if (l.contains('private') || l.contains('login') || l.contains('cookies') || l.contains('sign in')) {
      return 'Site ne yeh video bina login nahi di. Aam public video ke liye login ki zaroorat nahi hoti; yeh video private, '
          '18+ ya hata di gayi ho sakti hai. Link dobara check karein.$tail';
    }
    if (l.contains('unable to download webpage') || l.contains('timed out') || l.contains('network')) {
      return 'Site se rabta nahi hua. Internet check karein ya Tor on kar ke try karein.$tail';
    }
    if (l.contains('extractor error') || l.contains('unable to extract') || l.contains('no video formats')) {
      return 'Is site ne apna page badal diya hai, is liye video nahi mil saki. NexGrab ke Browser tab mein ye page khol '
          'kar video chalayein, wahan se download ho sakti hai.$tail';
    }
    return m;
  }

  static String _fmtDur(dynamic sec) {
    if (sec is! num || sec <= 0) return '';
    final s = sec.round(), h = s ~/ 3600, m = (s % 3600) ~/ 60, ss = (s % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
  }

  static String _mb(num b) => b <= 0 ? '' : '${(b / 1048576).toStringAsFixed(1)} MB';

  /// yt-dlp info -> VideoInfo. Quality ids: "ytdlp:<q>" ya Tor se "ytdlp-tor:<q>".
  static VideoInfo toInfo(String url, Map<String, dynamic> d, {bool viaTor = false}) {
    final pre = viaTor ? 'ytdlp-tor:' : 'ytdlp:';
    final heights = <int, num>{};
    final formats = d['formats'];
    if (formats is List) {
      for (final f in formats) {
        if (f is! Map) continue;
        final h = f['height'];
        final vc = (f['vcodec'] ?? '').toString();
        if (h is! int || vc == 'none') continue;
        num size = (f['filesize'] ?? f['filesize_approx'] ?? 0) as num;
        final dur = d['duration'];
        final tbr = f['tbr'];
        if (size <= 0 && dur is num && tbr is num) size = tbr * 1000 / 8 * dur;
        heights[h] = (heights[h] ?? 0) > size ? heights[h]! : size;
      }
    }
    // Seedhi MP4 files (audio+video ek saath, HLS nahi) - height ke hisaab se
    final prog = <int, Map>{};
    if (formats is List) {
      for (final f in formats) {
        if (f is! Map) continue;
        final h = f['height'], u = (f['url'] ?? '').toString();
        final proto = (f['protocol'] ?? '').toString();
        final ext = (f['ext'] ?? '').toString();
        if (h is! int || !u.startsWith('http') || !proto.startsWith('http') || proto.contains('m3u8') || proto.contains('dash')) continue;
        if ((f['vcodec'] ?? '').toString() == 'none' || (f['acodec'] ?? '').toString() == 'none' || ext != 'mp4') continue;
        prog[h] = f;
      }
    }
    final qs = <Quality>[Quality('${pre}best', 'Best')];
    final top = heights.isEmpty ? 0 : heights.keys.reduce((a, b) => a > b ? a : b);
    for (final t in const [1080, 720, 480, 360]) {
      if (top >= t - 60) {
        final near = heights.keys.where((h) => h <= t + 60).toList();
        final size = near.isEmpty ? 0 : heights[near.reduce((a, b) => a > b ? a : b)]!;
        // Tor par: seedhi file mile to usi Tor raaste se, hisson mein (IDM jaisa) - yt-dlp dobara site nahi kholta
        final pn = prog.keys.where((h) => h <= t + 60 && h > t - 100).toList();
        if (viaTor && pn.isNotEmpty) {
          final f = prog[pn.reduce((a, b) => a > b ? a : b)]!;
          qs.add(Quality('direct:mp4|${f['url']}', '${t}p', _mb(size)));
        } else {
          qs.add(Quality('$pre$t', '${t}p', _mb(size)));
        }
      }
    }
    qs.add(Quality('${pre}audio', 'MP3 Audio'));
    var thumb = (d['thumbnail'] ?? '').toString();
    if (thumb.isEmpty && d['thumbnails'] is List && (d['thumbnails'] as List).isNotEmpty) {
      final t = (d['thumbnails'] as List).last;
      if (t is Map) thumb = (t['url'] ?? '').toString();
    }
    return VideoInfo(
      url: url,
      title: (d['title'] ?? d['fulltitle'] ?? 'Video').toString(),
      thumbnail: thumb,
      uploader: (d['uploader'] ?? d['channel'] ?? '').toString(),
      duration: _fmtDur(d['duration']),
      platform: (d['extractor_key'] ?? Api.platformOf(url)).toString() + (viaTor ? ' • Tor' : ''),
      qualities: qs,
    );
  }

  /// Download: temp file ka path wapas (phir Downloads folder mein move hota hai).
  static Future<String> download(String id, String url, String q,
      {String? proxy, bool h264 = true, int conns = 8, String? referer, void Function(double p, String stage)? onProgress}) async {
    try {
      return await _download(id, url, q, proxy: proxy, h264: h264, conns: conns, referer: referer, onProgress: onProgress);
    } catch (e) {
      if (!_ytRetry(url, e) || '$e'.contains('Cancel') || _stopped.contains(id)) rethrow;
      return _download(id, url, q, proxy: proxy, h264: h264, conns: conns, referer: referer, onProgress: onProgress, alt: true);
    }
  }

  static Future<String> _download(String id, String url, String q,
      {String? proxy, bool h264 = true, int conns = 8, String? referer, void Function(double p, String stage)? onProgress, bool alt = false, bool fresh = false}) async {
    // Pehli koshish: Grab wali taaza maloomat (45 min tak). Dobara koshish (alt) hamesha site se naye sire se.
    final c = (alt || fresh) ? null : _infoJson[_ik(url, proxy)];
    final info = (c != null && DateTime.now().difference(c.$2) < const Duration(minutes: 45)) ? c.$1 : null;
    if (Platform.isWindows) {
      if (!fresh) _stopped.remove(id);
      try {
        return await DesktopYtDlp.download(id, url, q, proxy: proxy, conns: conns, alt: alt, referer: referer, info: info, onLine: (p, line) {
          if (line == 'convert') {
            onProgress?.call(1, 'convert');
            return;
          }
          final sz = _parseSize(line);
          if (sz > 0) sizes[id] = sz;
          onProgress?.call(p, 'download');
        });
      } catch (e) {
        if (info != null && !_stopped.contains(id) && !'$e'.contains('Cancel')) {
          _infoJson.remove(_ik(url, proxy));
          return await _download(id, url, q, proxy: proxy, h264: h264, conns: conns, referer: referer, onProgress: onProgress, alt: alt, fresh: true);
        }
        throw Exception(nice('$e'.replaceFirst('Exception: ', '')));
      }
    }
    _wire();
    if (!fresh) _stopped.remove(id);
    if (onProgress != null) _progress[id] = onProgress;
    try {
      final p = await _ch.invokeMethod<String>('download',
          {'id': id, 'url': url, 'q': q, 'proxy': proxy, 'h264': h264, 'conns': conns, 'alt': alt, 'referer': referer, 'info': info, 'jsc': await JscWeb.arg()});
      if (p == null) throw Exception('File nahi bani');
      return p;
    } on PlatformException catch (e) {
      // Purani maloomat se na chala (link expire waghera): ek dafa site se taaza maloomat le kar
      if (info != null && !_stopped.contains(id)) {
        _infoJson.remove(_ik(url, proxy)); // purani maloomat kaam nahi aayi - agli dafa naye sire se
        return await _download(id, url, q, proxy: proxy, h264: h264, conns: conns, referer: referer, onProgress: onProgress, alt: alt, fresh: true);
      }
      throw Exception(nice(e.message ?? 'Download nahi hua'));
    } finally {
      _progress.remove(id);
    }
  }

  /// Kisi bhi video file ko H.264 + AAC MP4 (agar pehle se na ho). Naya path wapas.
  static Future<String> ensureH264(String id, String path, {void Function(double p, String stage)? onProgress}) async {
    if (!Platform.isAndroid) return path; // PC par yt-dlp khud H.264 MP4 chunta hai
    _wire();
    if (onProgress != null) _progress[id] = onProgress;
    try {
      return await _ch.invokeMethod<String>('h264', {'id': id, 'path': path}) ?? path;
    } catch (_) {
      return path;
    } finally {
      _progress.remove(id);
    }
  }

  /// Android: yt-dlp ka chalta version. Pehli dafa bulane par init + (2 din baad) background update.
  static Future<String?> version() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _ch.invokeMethod<String>('version');
    } catch (_) {
      return null;
    }
  }

  /// Android: abhi GitHub se nayi yt-dlp. {version, msg}
  static Future<Map> update() async {
    try {
      return await _ch.invokeMethod<Map>('update') ?? {};
    } catch (e) {
      return {'msg': '$e'};
    }
  }

  static Future<void> cancel(String id) async {
    _stopped.add(id);
    if (Platform.isWindows) {
      DesktopYtDlp.cancel(id);
      return;
    }
    try {
      await _ch.invokeMethod('cancel', {'id': id});
    } catch (_) {}
  }
}

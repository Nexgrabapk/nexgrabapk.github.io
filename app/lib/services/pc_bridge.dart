import 'dart:async';
import '../desktop/pc_dialogs.dart';
import 'extension_export.dart';
import 'dart:convert';
import 'dart:io';

import '../config.dart';
import '../desktop/win_ghost.dart';
import 'api.dart';
import 'captures.dart';
import 'downloads.dart';
import 'ytdlp.dart';
import 'ytdlp_desktop.dart';

/// PC app ke andar chhota sa local server (sirf 127.0.0.1) - browser extension isi se baat karti hai.
/// IDM ki tarah: extension video ka link bhejti hai, app qualities batati hai, user chunta hai, download app mein.
class PcBridge {
  PcBridge._();
  static const port = 47811;
  static HttpServer? _srv;
  static final Map<String, VideoInfo> _infos = {};
  static final Map<String, DownloadItem?> _caps = {}; // token -> download (null = user abhi naam / folder chun raha hai)

  /// App ki window dikhao (tray se / doosri dafa app kholne par)
  static void Function()? onShow;

  /// Right-click / popup se link: app khol kar Grab par link daalo
  static void Function(String url)? onGrab;

  /// Extension se naya download shuru hua -> chhoti download bar dikhao
  static void Function(DownloadItem item)? onDownload;

  /// Extension ki pakdi hui streams se qualities. Referer = jis player (server) ne stream mangwayi.
  static Future<VideoInfo?> _fromMedia(List<Map> media, String title) async {
    for (final m in media.where((m) => m['k'] == 'hls').take(2)) {
      final u = '${m['u']}', ref = '${m['ref'] ?? ''}';
      try {
        if (ref.startsWith('http')) YtDlp.referers[u] = ref;
        final raw = jsonDecode(await DesktopYtDlp.info(u, referer: ref.startsWith('http') ? ref : null)
            .timeout(const Duration(seconds: 40))) as Map<String, dynamic>;
        if (title.isNotEmpty) raw['title'] = title;
        final i = YtDlp.toInfo(u, raw);
        if (i.qualities.isNotEmpty) return i;
      } catch (_) {}
    }
    for (final m in media.where((m) => m['k'] == 'mp4').take(1)) {
      final u = '${m['u']}', ref = '${m['ref'] ?? ''}';
      if (ref.startsWith('http')) Downloads.extraHeaders[u] = {'Referer': ref};
      return Api.directInfo(u, name: title.isEmpty ? null : title);
    }
    return null;
  }

  /// true = server chal gaya. false = port pehle se kisi aur NexGrab ke paas (app pehle se khuli hai)
  static Future<bool> start() async {
    if (_srv != null) return true;
    try {
      _srv = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    } catch (_) {
      return false;
    }
    _srv!.listen(_handle, onError: (_) {});
    return true;
  }

  /// Pehle se khuli app ko kaho ke window dikhaye
  static Future<bool> pokeRunning() async {
    try {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 2);
      final r = await (await c.post('127.0.0.1', port, '/show')
            ..headers.set('X-NexGrab', '1'))
          .close();
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static bool _allowed(HttpRequest r) {
    final o = r.headers.value('origin') ?? '';
    // Sirf browser extension (ya app khud). Koi website app ko control na kar sake.
    final okOrigin = o.isEmpty || o.startsWith('chrome-extension://') || o.startsWith('moz-extension://') ||
        o.startsWith('extension://');
    return okOrigin && r.headers.value('x-nexgrab') == '1';
  }

  static Future<void> _handle(HttpRequest r) async {
    final res = r.response;
    final o = r.headers.value('origin') ?? '';
    if (o.isNotEmpty && (o.startsWith('chrome-extension://') || o.startsWith('moz-extension://') || o.startsWith('extension://'))) {
      res.headers.set('Access-Control-Allow-Origin', o);
      res.headers.set('Access-Control-Allow-Headers', 'Content-Type, X-NexGrab');
      res.headers.set('Access-Control-Allow-Methods', 'GET, POST');
    }
    Future<void> send(int code, Object body) async {
      res.statusCode = code;
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode(body));
      await res.close();
    }

    try {
      if (r.method == 'OPTIONS') return send(204, {});
      if (r.uri.path == '/ping') {
        return send(200, {'ok': true, 'app': 'NexGrab', 'version': AppConfig.appVersion, 'ext': ExtensionExport.bundled});
      }
      if (!_allowed(r)) return send(403, {'error': 'forbidden'});
      final body = r.method == 'POST' ? await utf8.decoder.bind(r).join() : '';
      final j = body.isEmpty ? <String, dynamic>{} : (jsonDecode(body) as Map).cast<String, dynamic>();

      switch (r.uri.path) {
        case '/show':
          onShow?.call();
          return send(200, {'ok': true});
        case '/grab':
          final u = (j['url'] ?? '').toString();
          if (u.startsWith('http')) onGrab?.call(j['list'] == true ? 'list:$u' : u);
          return send(200, {'ok': true});
        case '/file':
          // Chrome ka apna download: NexGrab pakar leta hai (cookies + referer ke saath, hisson mein)
          final fu = (j['url'] ?? '').toString();
          if (!fu.startsWith('http')) return send(400, {'error': 'Link sahi nahi'});
          Downloads.extraHeaders[fu] = {
            if ((j['cookie'] ?? '').toString().isNotEmpty) 'Cookie': j['cookie'].toString(),
            if ((j['referrer'] ?? '').toString().startsWith('http')) 'Referer': j['referrer'].toString(),
            'User-Agent': (j['ua'] ?? 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36').toString(),
          };
          final fi = Api.directInfo(fu, name: (j['name'] ?? '').toString().split(RegExp(r'[\\/]')).last);
          // IDM jaisa: pehle naam / jagah poochho (window), phir download
          unawaited(PcDialogs.request(fi, fi.qualities.first).then((it) {
            if (it != null) onDownload?.call(it);
          }));
          return send(200, {'ok': true});
        case '/info':
          final url = (j['url'] ?? '').toString();
          if (!url.startsWith('http')) return send(400, {'error': 'Link sahi nahi'});
          VideoInfo? info;
          final media = (j['media'] is List ? j['media'] as List : const []).whereType<Map>().toList();
          final title = (j['title'] ?? '').toString();
          Object? err;
          try {
            // Player ki stream pakdi gayi ho to page par zyada intezar nahi (anime waghera ke embed servers)
            info = await Api.fetchInfo(url).timeout(Duration(seconds: media.isEmpty ? 95 : 40));
          } on TimeoutException {
            err = 'Is page se video nahi mili (bahut der lagi)';
          } catch (e) {
            err = e;
          }
          // IDM jaisa: player ne jo stream chalayi (m3u8 / mp4), wohi utaaro
          info ??= await _fromMedia(media, title);
          if (info == null) {
            // Page se nahi nikli magar video ka seedha link (mp4) mila ho to wohi
            final src = (j['src'] ?? '').toString();
            if (src.startsWith('http')) {
              info = Api.directInfo(src, name: title);
            } else {
              return send(422, {
                'error': '${err ?? 'Video nahi mili'}'.replaceFirst('Exception: ', '').replaceFirst('ApiException: ', '') +
                    (media.isEmpty && !YtDlp.isBotBlock('$err') ? '. Video ko chala (play) kar ke dobara Download dabayein.' : '')
              });
            }
          }
          final token = DateTime.now().microsecondsSinceEpoch.toString();
          _infos[token] = info;
          if (_infos.length > 50) _infos.remove(_infos.keys.first);
          return send(200, {
            'token': token,
            'title': info.title,
            'thumbnail': info.thumbnail,
            'duration': info.duration,
            'platform': info.platform,
            'qualities': [for (final q in info.qualities) {'id': q.id, 'label': q.label, 'size': q.size ?? ''}],
          });
        // YouTube, IDM jaisa: Chrome mein chalti video ka data (extension: yt-page.js)
        case '/cap/start':
          final vid = '${j['vid']}', h = (j['h'] as num?)?.toInt() ?? 720;
          if (!RegExp(r'^[\w-]{11}$').hasMatch(vid)) return send(400, {'error': 'Video sahi nahi'});
          final n = (j['size'] as num?)?.toInt() ?? 0;
          final q = Quality('cap:$h', h == 0 ? 'MP3 Audio' : '${h}p', n > 0 ? '${(n / 1048576).toStringAsFixed(1)} MB' : null);
          final ci = VideoInfo(
              url: 'https://www.youtube.com/watch?v=$vid', title: '${j['title'] ?? 'YouTube video'}', thumbnail: 'https://i.ytimg.com/vi/$vid/hqdefault.jpg',
              uploader: '', duration: '', platform: 'YouTube', qualities: [q]);
          final token = Downloads.newId();
          _caps[token] = null;
          unawaited(PcDialogs.request(ci, q).then((it) {
            if (it == null) {
              _caps.remove(token);
              return;
            }
            _caps[token] = it;
            onDownload?.call(it);
          }));
          return send(200, {'token': token});
        case '/cap/poll':
          final token = '${j['token']}';
          if (!_caps.containsKey(token)) return send(200, {'state': 'no'});
          final it = _caps[token];
          if (it == null) return send(200, {'state': 'ask'});
          if (Capture.all.containsKey(it.id)) {
            _caps.remove(token);
            WinGhost.watch(it.id);
            return send(200, {'state': 'go', 'url': Downloads.capUrl(it)});
          }
          if (!it.active) _caps.remove(token);
          return send(200, {'state': it.active ? 'wait' : 'no'});
        case '/cap/hello':
          final c = Capture.all['${j['id']}'];
          if (c == null || c.stop || c.hello) return send(200, {'ok': false});
          c.hello = true;
          WinGhost.watch(c.id); // Resume: page aam tab mein khula tha, ab apni window mein jayega
          c.last = DateTime.now();
          return send(200, {'ok': true});
        case '/cap/data':
          final c = Capture.all['${j['id']}'];
          if (c != null && !c.stop) await c.data('${j['k']}', '${j['d']}', j['reset'] == true);
          return send(200, {'stop': c == null || c.stop});
        case '/cap/stat':
          final c = Capture.all['${j['id']}'];
          c?.stat((j['p'] as num?)?.toDouble() ?? 0, end: j['end'] == true, err: '${j['err'] ?? ''}');
          return send(200, {'stop': c == null || c.stop});
        case '/download':
          final info = _infos[(j['token'] ?? '').toString()];
          if (info == null) return send(404, {'error': 'Dobara try karein'});
          final q = info.qualities.firstWhere((x) => x.id == j['qid'], orElse: () => info.qualities.first);
          unawaited(PcDialogs.request(info, q).then((it) {
            if (it != null) onDownload?.call(it);
          }));
          return send(200, {'ok': true});
        default:
          return send(404, {'error': 'not found'});
      }
    } catch (e) {
      try {
        await send(500, {'error': '$e'});
      } catch (_) {}
    }
  }
}

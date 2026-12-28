import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

/// PC (Windows) par yt-dlp.exe + ffmpeg.exe. Installer saath laata hai (tools\),
/// na hon to pehli dafa khud download.
class DesktopYtDlp {
  DesktopYtDlp._();
  static final Map<String, Process> _procs = {};
  static String? _bin;
  static Future<void>? _updating;

  static String get _exeDir => File(Platform.resolvedExecutable).parent.path;
  static String? _ff;

  // yt-dlp ka "folder" wala roop (yt-dlp_win.zip): yeh apni doosri copy nahi chalata,
  // is liye koi CMD window nahi khulti (single yt-dlp.exe har dafa ek console kholta tha).
  static const _zipUrl = 'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_win.zip';

  static bool _isDirBuild(String d) => File('$d\\yt-dlp.exe').existsSync() && Directory('$d\\_internal').existsSync();

  /// yt-dlp.exe ka folder
  static Future<String> binDir() async {
    if (_bin != null) return _bin!;
    final bundled = '$_exeDir\\tools';
    final sup = '${(await getApplicationSupportDirectory()).path}\\ytdlp';
    _ff = File('$bundled\\ffmpeg.exe').existsSync() ? bundled : null;
    // Naya download kiya hua (update) pehle, phir installer wala
    for (final d in [sup, bundled]) {
      if (_isDirBuild(d)) return _bin = d;
    }
    await _fetch(sup);
    return _bin = sup;
  }

  /// Naya yt-dlp (zip) utaar kar [dir] mein rakho
  static Future<void> _fetch(String dir) async {
    final tmp = '${(await getTemporaryDirectory()).path}\\ytdlp_new';
    final zip = '$tmp.zip';
    await Dio().download(_zipUrl, zip);
    try {
      await Directory(tmp).delete(recursive: true);
    } catch (_) {}
    await extractFileToDisk(zip, tmp);
    // zip ke andar ek folder ho sakta hai
    var root = tmp;
    if (!File('$tmp\\yt-dlp.exe').existsSync()) {
      final sub = Directory(tmp).listSync().whereType<Directory>().firstWhere(
            (d) => File('${d.path}\\yt-dlp.exe').existsSync(),
            orElse: () => Directory(tmp),
          );
      root = sub.path;
    }
    if (!File('$root\\yt-dlp.exe').existsSync()) throw Exception('yt-dlp nahi mila');
    try {
      await Directory(dir).delete(recursive: true);
    } catch (_) {}
    await Directory(root).rename(dir).catchError((_) async {
      // doosri drive ho to copy
      await Process.run('xcopy', [root, dir, '/E', '/I', '/Y', '/Q']);
      return Directory(dir);
    });
    try {
      await File(zip).delete();
    } catch (_) {}
  }

  static Future<String> get _exe async => '${await binDir()}\\yt-dlp.exe';

  /// Hafte mein ek dafa chupke se naya yt-dlp (sites badalti rehti hain)
  static Future<void> selfUpdate() => _updating ??= () async {
        try {
          final f = File('${(await getApplicationSupportDirectory()).path}\\ytdlp_updated.txt');
          final last = f.existsSync() ? DateTime.tryParse(f.readAsStringSync().trim()) : null;
          if (last == null) {
            // Pehli dafa: installer wala yt-dlp abhi naya hai
            f.writeAsStringSync(DateTime.now().toIso8601String());
            return;
          }
          if (DateTime.now().difference(last).inDays < 7) return;
          final sup = '${(await getApplicationSupportDirectory()).path}\\ytdlp';
          if (_procs.isNotEmpty) return; // download chal raha ho to abhi nahi
          await _fetch(sup);
          _bin = sup;
          f.writeAsStringSync(DateTime.now().toIso8601String());
        } catch (_) {}
      }();

  /// yt-dlp ka likha hua. Windows par wo purani codepage mein bhi likh deta tha: ek ’ par poora jawab "FormatException" ban jata tha
  static const text = Utf8Decoder(allowMalformed: true);

  /// ffmpeg chupke se. Khaali = theek, warna us ka error
  static Future<String> ffmpeg(List<String> args) async {
    await binDir();
    final p = await Process.start(_ff == null ? 'ffmpeg' : '$_ff\\ffmpeg.exe', ['-v', 'error', '-nostdin', '-y', ...args], mode: ProcessStartMode.detachedWithStdio);
    unawaited(p.stdout.drain<void>());
    return (await p.stderr.transform(text).join()).trim();
  }

  /// Console window na khule (DETACHED) aur poora output mile
  static Future<(String, String)> _run(List<String> args) async {
    final p = await Process.start(await _exe, args, mode: ProcessStartMode.detachedWithStdio);
    final out = p.stdout.transform(text).join();
    final err = p.stderr.transform(text).join();
    return (await out, await err);
  }

  static List<String> _base(String? proxy, {bool alt = false, bool dl = false, String url = ''}) => [
        // Pehli koshish Android wali: YouTube se ek hi tareeqe se poocho. Pehle ek click par 2 + 3 tareeqe chalte thay aur
        // YouTube "bot" keh kar rok deta tha
        if (!alt && RegExp(r'youtube\.com|youtu\.be').hasMatch(url)) ...['--extractor-args', 'youtube:player_client=visionos'],
        // YouTube: sab settings EK --extractor-args mein (doosra pehle ko mita deta hai).
        // dl: 10MB tukre ek saath (asli % progress, YouTube throttle/403 nahi)
        if (alt) ...['--extractor-args', 'youtube:player_client=tv_samsung'],
        '--encoding', 'utf-8',
        '--no-playlist',
        '--no-warnings',
        '--no-check-certificates',
        if (_ff != null) ...['--ffmpeg-location', _ff!],
        // YouTube ka JS engine (deno) - purani app bhi yahi use karti thi
        if (_ff != null && File('$_ff\\deno.exe').existsSync()) ...['--js-runtimes', 'deno:$_ff\\deno.exe'],
        '--socket-timeout', proxy == null ? '40' : '90',
        '--retries', proxy == null ? '5' : '15',
        '--fragment-retries', proxy == null ? '15' : '40',
        if (proxy != null && proxy.isNotEmpty) ...['--proxy', proxy],
        '--add-header', 'Accept-Language:en-US,en;q=0.9',
      ];

  static Future<String> info(String url, {String? proxy, bool alt = false, String? referer, int list = 0}) async {
    await binDir();
    final (out, err) = await _run([..._base(proxy, alt: alt, url: url), if (referer != null) ...['--referer', referer], if (list > 0) ...['--yes-playlist', '--flat-playlist', '--playlist-end', '$list'], '-J', url]);
    final s = out.trim();
    if (s.startsWith('{')) return s;
    final e = err.split('\n').where((l) => l.contains('ERROR')).join(' ').replaceAll('ERROR: ', '').trim();
    throw Exception(e.isEmpty ? (err.trim().isEmpty ? 'Video nahi mili' : err.trim()) : e);
  }

  /// id -> KB/s (0 = koi had nahi)
  static final limits = <String, int>{};

  /// Download; file ka path wapas. onLine: yt-dlp ki har progress line.
  static Future<String> download(String id, String url, String q,
      {String? proxy, int conns = 8, bool alt = false, String? referer, String? info, void Function(double p, String line)? onLine}) async {
    await binDir();
    final dir = Directory('${(await getTemporaryDirectory()).path}\\nexgrab\\$id');
    await dir.create(recursive: true);
    // Grab ki maloomat mili ho to site se dobara nahi poochte (YouTube bar bar poochne par "bot" keh kar rokta hai)
    final inf = File('${dir.path}\\info.json');
    if (info != null) await inf.writeAsString(info);
    final args = [
      ..._base(proxy, alt: alt, dl: true, url: url),
      if (referer != null) ...['--referer', referer],
      '-o', '${dir.path}\\%(title).80B.%(ext)s',
      '--restrict-filenames',
      '--no-mtime',
      '--newline',
      '--continue',
      // Speed limiter: had har connection par lagti hai, is liye had ho to ek hi connection
      if ((limits[id] ?? 0) > 0) ...['--limit-rate', '${limits[id]}K'],
      '--concurrent-fragments', (limits[id] ?? 0) > 0 ? '1' : '${conns.clamp(1, 16)}',
      if (q == 'audio') ...['-f', 'ba/b', '-x', '--audio-format', 'mp3', '--audio-quality', '192K']
      else ...[
        '-f',
        () {
          final cap = RegExp(r'^\d+$').hasMatch(q) ? '[height<=$q]' : '';
          return 'bv*$cap[vcodec^=avc1]+ba[acodec^=mp4a]/bv*$cap+ba/b$cap/b';
        }(),
        '-S', 'vcodec:h264,res,acodec:aac',
        '--merge-output-format', 'mp4',
      ],
      if (info != null) ...['--load-info-json', inf.path] else url,
    ];
    final p = await Process.start(await _exe, args, mode: ProcessStartMode.detachedWithStdio);
    _procs[id] = p;
    final errBuf = StringBuffer();
    final pct = RegExp(r'\[download\]\s+([\d.]+)%');
    final outDone = p.stdout.transform(text).transform(const LineSplitter()).forEach((l) {
      final m = pct.firstMatch(l);
      if (m != null) onLine?.call((double.tryParse(m.group(1)!) ?? 0) / 100, l);
      if (l.contains('[Merger]') || l.contains('[ExtractAudio]')) onLine?.call(1, 'convert');
    });
    final errDone = p.stderr.transform(text).forEach(errBuf.write);
    await Future.wait([outDone, errDone]);
    final killed = !_procs.containsKey(id);
    _procs.remove(id);
    if (killed) throw Exception('Cancel');
    final files = dir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => !f.path.contains('.part') && !f.path.endsWith('.ytdl') && !f.path.endsWith('.json') && f.lengthSync() > 0)
        .toList()
      ..sort((a, b) => b.lengthSync().compareTo(a.lengthSync()));
    if (files.isEmpty) {
      final e = errBuf.toString().split('\n').where((l) => l.contains('ERROR')).join(' ').replaceAll('ERROR: ', '').trim();
      throw Exception(e.isEmpty ? 'File nahi bani' : e);
    }
    return files.first.path;
  }

  static void cancel(String id) {
    final p = _procs.remove(id);
    if (p == null) return;
    try {
      // yt-dlp apne bachay (ffmpeg) ke saath band
      Process.start('taskkill', ['/PID', '${p.pid}', '/T', '/F'], mode: ProcessStartMode.detached);
    } catch (_) {
      p.kill();
    }
  }
}

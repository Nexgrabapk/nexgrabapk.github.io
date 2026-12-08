import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

  /// yt-dlp.exe ka folder (ffmpeg bhi wahin)
  static Future<String> binDir() async {
    if (_bin != null) return _bin!;
    final bundled = '$_exeDir\\tools';
    final sup = '${(await getApplicationSupportDirectory()).path}\\tools';
    // Updates ke liye likhne wali jagah: pehle app ke saath wala folder (user install = likh sakte hain)
    for (final d in [bundled, sup]) {
      if (File('$d\\yt-dlp.exe').existsSync()) return _bin = d;
    }
    await Directory(sup).create(recursive: true);
    await Dio().download('https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe', '$sup\\yt-dlp.exe');
    return _bin = sup;
  }

  static Future<String> get _exe async => '${await binDir()}\\yt-dlp.exe';

  /// Har start par chupke se naya yt-dlp (sites badalti rehti hain)
  static Future<void> selfUpdate() => _updating ??= () async {
        try {
          final p = await Process.start(await _exe, ['-U'], mode: ProcessStartMode.detachedWithStdio);
          await p.stdout.drain<void>();
          await p.stderr.drain<void>();
        } catch (_) {}
      }();

  /// Console window na khule (DETACHED) aur poora output mile
  static Future<(String, String)> _run(List<String> args) async {
    final p = await Process.start(await _exe, args, mode: ProcessStartMode.detachedWithStdio);
    final out = p.stdout.transform(utf8.decoder).join();
    final err = p.stderr.transform(utf8.decoder).join();
    return (await out, await err);
  }

  static List<String> _base(String? proxy) => [
        '--no-playlist',
        '--no-warnings',
        '--no-check-certificates',
        if (_bin != null && File('$_bin\\ffmpeg.exe').existsSync()) ...['--ffmpeg-location', _bin!],
        '--socket-timeout', proxy == null ? '40' : '90',
        '--retries', proxy == null ? '5' : '15',
        '--fragment-retries', proxy == null ? '15' : '40',
        if (proxy != null && proxy.isNotEmpty) ...['--proxy', proxy],
        '--add-header', 'Accept-Language:en-US,en;q=0.9',
      ];

  static Future<String> info(String url, {String? proxy}) async {
    await binDir();
    final (out, err) = await _run([..._base(proxy), '-J', url]);
    final s = out.trim();
    if (s.startsWith('{')) return s;
    final e = err.split('\n').where((l) => l.contains('ERROR')).join(' ').replaceAll('ERROR: ', '').trim();
    throw Exception(e.isEmpty ? (err.trim().isEmpty ? 'Video nahi mili' : err.trim()) : e);
  }

  /// Download; file ka path wapas. onLine: yt-dlp ki har progress line.
  static Future<String> download(String id, String url, String q,
      {String? proxy, int conns = 8, void Function(double p, String line)? onLine}) async {
    await binDir();
    final dir = Directory('${(await getTemporaryDirectory()).path}\\nexgrab\\$id');
    await dir.create(recursive: true);
    final args = [
      ..._base(proxy),
      '-o', '${dir.path}\\%(title).80B.%(ext)s',
      '--restrict-filenames',
      '--no-mtime',
      '--newline',
      '--continue',
      '--concurrent-fragments', '${conns.clamp(1, 16)}',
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
      url,
    ];
    final p = await Process.start(await _exe, args, mode: ProcessStartMode.detachedWithStdio);
    _procs[id] = p;
    final errBuf = StringBuffer();
    final pct = RegExp(r'\[download\]\s+([\d.]+)%');
    final outDone = p.stdout.transform(utf8.decoder).transform(const LineSplitter()).forEach((l) {
      final m = pct.firstMatch(l);
      if (m != null) onLine?.call((double.tryParse(m.group(1)!) ?? 0) / 100, l);
      if (l.contains('[Merger]') || l.contains('[ExtractAudio]')) onLine?.call(1, 'convert');
    });
    final errDone = p.stderr.transform(utf8.decoder).forEach(errBuf.write);
    await Future.wait([outDone, errDone]);
    final killed = !_procs.containsKey(id);
    _procs.remove(id);
    if (killed) throw Exception('Cancel');
    final files = dir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => !f.path.contains('.part') && !f.path.endsWith('.ytdl') && f.lengthSync() > 0)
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
      Process.run('taskkill', ['/PID', '${p.pid}', '/T', '/F']);
    } catch (_) {
      p.kill();
    }
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'bg.dart';

const _video = 'mp4 mkv webm avi mov m4v 3gp flv wmv ts m2ts mts mpg mpeg vob ogv divx rmvb rm asf f4v m3u8';
const _audio = 'mp3 m4a aac wav flac ogg opus wma amr ac3 dts mka aiff ape';

String extOf(String n) => RegExp(r'\.([A-Za-z0-9]{1,5})$').firstMatch(n)?.group(1)?.toLowerCase() ?? '';
bool isVideo(String n) => _video.split(' ').contains(extOf(n));
bool isAudio(String n) => _audio.split(' ').contains(extOf(n));
bool isMedia(String n) => isVideo(n) || isAudio(n);
bool isArchive(String n) => const ['zip', 'rar', '7z'].contains(extOf(n));

class ArcEntry {
  final String path; // archive ke andar poora naam
  final int size;
  final bool locked;
  final int method, packed, header; // sirf ZIP: 0 = bina dabaye rakhi hui
  const ArcEntry(this.path, this.size, {this.locked = false, this.method = -1, this.packed = 0, this.header = -1});
  String get name => path.split(RegExp(r'[/\\]')).last;

  /// Bina nikale seedha chal sakti hai (videos aam tor par aise hi rakhi hoti hain)
  bool get direct => method == 0 && !locked;
}

/// ZIP / RAR / 7z ke andar ki files. ZIP khud parhte hain; RAR aur 7z libarchive se (Android).
class ArchiveFiles {
  final String path;
  ArchiveFiles(this.path);
  bool _stop = false;
  Isolate? _iso;
  ReceivePort? _port;

  bool get zip => extOf(path) == 'zip';

  Future<List<ArcEntry>> list() async {
    final l = zip ? await _zipList(path) : await _otherList();
    return l.where((e) => e.name.isNotEmpty && !e.path.startsWith('__MACOSX')).toList();
  }

  Future<List<ArcEntry>> _otherList() async {
    return [for (final m in await Bg.arcList(path)) ArcEntry('${m['name']}', (m['size'] as num).toInt(), locked: m['locked'] == true)];
  }

  static Future<List<ArcEntry>> _zipList(String path) async {
    final f = await File(path).open();
    Future<ByteData> at(int p, int n) async {
      await f.setPosition(p);
      return ByteData.sublistView(await f.read(n));
    }

    int u64(ByteData d, int o) => d.getUint32(o, Endian.little) + d.getUint32(o + 4, Endian.little) * 0x100000000;
    try {
      final len = await f.length();
      final n = min(len, 65557);
      final t = await at(len - n, n);
      var e = -1;
      for (var i = n - 22; i >= 0; i--) {
        if (t.getUint32(i, Endian.little) == 0x06054b50) {
          e = i;
          break;
        }
      }
      if (e < 0) throw Exception('ZIP adhoori ya kharab hai');
      var count = t.getUint16(e + 10, Endian.little);
      var size = t.getUint32(e + 12, Endian.little), off = t.getUint32(e + 16, Endian.little);
      if ((off == 0xffffffff || size == 0xffffffff || count == 0xffff) && e >= 20 && t.getUint32(e - 20, Endian.little) == 0x07064b50) {
        final z = await at(u64(t, e - 20 + 8), 56);
        count = u64(z, 32);
        size = u64(z, 40);
        off = u64(z, 48);
      }
      if (off + size > len || size > 64 << 20) throw Exception('ZIP adhoori ya kharab hai');
      final d = await at(off, size);
      final out = <ArcEntry>[];
      var p = 0;
      while (p + 46 <= d.lengthInBytes && d.getUint32(p, Endian.little) == 0x02014b50) {
        final flag = d.getUint16(p + 8, Endian.little), method = d.getUint16(p + 10, Endian.little);
        var packed = d.getUint32(p + 20, Endian.little), real = d.getUint32(p + 24, Endian.little);
        final nl = d.getUint16(p + 28, Endian.little), xl = d.getUint16(p + 30, Endian.little), cl = d.getUint16(p + 32, Endian.little);
        var header = d.getUint32(p + 42, Endian.little);
        final raw = Uint8List.sublistView(d, p + 46, p + 46 + nl);
        // 4 GB se bari: asli number "extra" hisse mein
        for (var x = p + 46 + nl; x + 4 <= p + 46 + nl + xl;) {
          final id = d.getUint16(x, Endian.little), l = d.getUint16(x + 2, Endian.little);
          if (id == 1) {
            var q = x + 4;
            if (real == 0xffffffff) {
              real = u64(d, q);
              q += 8;
            }
            if (packed == 0xffffffff) {
              packed = u64(d, q);
              q += 8;
            }
            if (header == 0xffffffff) header = u64(d, q);
          }
          x += 4 + l;
        }
        String name;
        try {
          name = utf8.decode(raw);
        } catch (_) {
          name = latin1.decode(raw);
        }
        if (!name.endsWith('/')) {
          out.add(ArcEntry(name, real, locked: flag & 1 == 1, method: method, packed: packed, header: header));
        }
        p += 46 + nl + xl + cl;
      }
      return out;
    } finally {
      await f.close();
    }
  }

  /// ZIP mein is file ka data kahan se shuru hai
  static Future<int> dataAt(String path, ArcEntry e) async {
    final f = await File(path).open();
    try {
      await f.setPosition(e.header);
      final h = ByteData.sublistView(await f.read(30));
      if (h.lengthInBytes < 30 || h.getUint32(0, Endian.little) != 0x04034b50) throw Exception('ZIP kharab hai');
      return e.header + 30 + h.getUint16(26, Endian.little) + h.getUint16(28, Endian.little);
    } finally {
      await f.close();
    }
  }

  /// [e] ko [out] par nikalo. [onProgress] 0..1. Beech mein [cancel] ho to adhoori file mit jati hai.
  Future<void> extract(ArcEntry e, String out, {void Function(double)? onProgress}) async {
    if (e.locked) throw Exception('Is file par password laga hai, NexGrab isay nahi khol sakta');
    final f = File(out);
    var going = true;
    Future<void> watch() async {
      while (going) {
        await Future.delayed(const Duration(milliseconds: 400));
        try {
          if (going && e.size > 0) onProgress?.call((await f.length() / e.size).clamp(0.0, 1.0));
        } catch (_) {}
      }
    }

    watch();
    try {
      if (zip) {
        if (e.method != 0 && e.method != 8) throw Exception('Is ZIP ka tareeqa (${e.method}) nahi chalta');
        await _unzip(e, await dataAt(path, e), out);
      } else {
        await Bg.arcExtract(path, e.path, out);
      }
      if (_stop) throw Exception('Rok diya');
      if (e.size > 0 && await f.length() != e.size) throw Exception('File poori nahi nikli (archive adhoori ya kharab hai)');
    } catch (_) {
      try {
        await f.delete();
      } catch (_) {}
      rethrow;
    } finally {
      going = false;
    }
  }

  Future<void> _unzip(ArcEntry e, int at, String out) async {
    final port = _port = ReceivePort();
    _iso = await Isolate.spawn(_inflate, (port.sendPort, path, out, at, e.packed, e.method));
    final r = await port.first;
    port.close();
    if (r is String) throw Exception(r.isEmpty ? 'Rok diya' : r);
  }

  static void _inflate((SendPort, String, String, int, int, int) a) {
    final (port, path, out, at, packed, method) = a;
    try {
      final i = File(path).openSync(), o = File(out).openSync(mode: FileMode.write);
      try {
        i.setPositionSync(at);
        final z = method == 8 ? RawZLibFilter.inflateFilter(raw: true) : null;
        var left = packed;
        while (left > 0) {
          final b = i.readSync(min(left, 256 << 10));
          if (b.isEmpty) throw Exception('ZIP adhoori hai');
          left -= b.length;
          if (z == null) {
            o.writeFromSync(b);
            continue;
          }
          z.process(b, 0, b.length);
          for (var c = z.processed(flush: false); c != null; c = z.processed(flush: false)) {
            o.writeFromSync(c);
          }
        }
        for (var c = z?.processed(end: true); c != null; c = z!.processed(end: true)) {
          o.writeFromSync(c);
        }
      } finally {
        i.closeSync();
        o.closeSync();
      }
      port.send(true);
    } catch (e) {
      port.send('$e'.replaceFirst('Exception: ', ''));
    }
  }

  /// "Film.mkv.zip": server ne video ke naam par .zip laga diya. Asal mein ZIP na ho to sirf naam theek;
  /// waqai ZIP ho aur us mein yehi ek video ho to nikaal kar ZIP hata do. Kuch aur ho to file jaisi hai waisi.
  static bool videoZip(String p) => extOf(p) == 'zip' && isVideo(p.substring(0, p.length - 4));

  static Future<String> openVideoZip(String path, String Function(String name) place,
      {void Function(double)? onProgress, void Function(ArchiveFiles job)? onJob}) async {
    if (!videoZip(path)) return path;
    final name = path.split(RegExp(r'[/\\]')).last;
    final r = await File(path).open();
    final h = await r.read(4);
    await r.close();
    if (h.length < 4) return path;
    if (h[0] != 0x50 || h[1] != 0x4b) {
      final out = place(name.substring(0, name.length - 4));
      await File(path).rename(out);
      return out;
    }
    final job = ArchiveFiles(path);
    final List<ArcEntry> l;
    try {
      l = await job.list();
    } catch (_) {
      return path;
    }
    final v = l.where((e) => isVideo(e.name)).toList();
    final all = l.fold<int>(0, (a, e) => a + e.size);
    if (v.length != 1 || v.first.locked || v.first.size < all * 0.95) return path;
    onJob?.call(job);
    final out = place(v.first.name);
    try {
      await job.extract(v.first, out, onProgress: onProgress);
    } catch (_) {
      return path; // jagah kam / password / kharab: ZIP mehfooz rahe
    }
    await File(path).delete();
    return out;
  }

  void cancel() {
    _stop = true;
    _iso?.kill(priority: Isolate.immediate);
    _port?.sendPort.send('');
    if (Platform.isAndroid) Bg.arcStop();
  }

  /// Chalane ke liye waqti jagah. Har dafa pichli nikali hui file mita di jati hai.
  static Future<Directory> playDir() async {
    final d = Directory('${(await getTemporaryDirectory()).path}${Platform.pathSeparator}nxplay');
    try {
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
    await d.create(recursive: true);
    return d;
  }
}

/// ZIP ke andar rakhi video ko bina nikale chalane ke liye: sirf isi phone ke andar (127.0.0.1) chhota server
class ZipStream {
  ZipStream._(this._s, this.urls);
  final HttpServer _s;
  final List<String> urls; // entries ki tarteeb se

  static Future<ZipStream> open(String path, List<ArcEntry> entries) async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final r = Random.secure();
    final key = [for (var i = 0; i < 16; i++) r.nextInt(36).toRadixString(36)].join();
    final paths = {for (final (i, e) in entries.indexed) '/$key/$i.${extOf(e.name)}': e};
    final starts = <ArcEntry, int>{};
    s.listen((q) async {
      final o = q.response;
      try {
        final e = paths[q.uri.path];
        if (e == null) {
          o.statusCode = 404;
          return;
        }
        final at = starts[e] ??= await ArchiveFiles.dataAt(path, e);
        var from = 0, to = e.size - 1;
        final m = RegExp(r'bytes=(\d*)-(\d*)').firstMatch(q.headers.value('range') ?? '');
        if (m != null) {
          if (m.group(1)!.isEmpty) {
            from = max(0, e.size - (int.tryParse(m.group(2)!) ?? 0));
          } else {
            from = int.parse(m.group(1)!);
            to = min(to, int.tryParse(m.group(2)!) ?? to);
          }
          if (from > to) {
            o.statusCode = 416;
            return;
          }
          o.statusCode = 206;
          o.headers.set('Content-Range', 'bytes $from-$to/${e.size}');
        }
        o.headers.set('Accept-Ranges', 'bytes');
        o.headers.contentType = ContentType.binary;
        o.contentLength = to - from + 1;
        if (q.method != 'HEAD') await o.addStream(File(path).openRead(at + from, at + to + 1));
      } catch (_) {
        // player ne aage/peeche kiya: purana connection band
      } finally {
        try {
          await o.close();
        } catch (_) {}
      }
    });
    return ZipStream._(s, [for (final p in paths.keys) 'http://127.0.0.1:${s.port}$p']);
  }

  Future<void> close() => _s.close(force: true);
}

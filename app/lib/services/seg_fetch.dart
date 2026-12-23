import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'big_file.dart';
import 'seg_plan.dart';

/// Server ne maanga hua hissa nahi diya (poori file ya login page bhej diya)
class NoRange implements Exception {
  final int code;
  NoRange(this.code);
  @override
  String toString() => 'Server ne hissa nahi diya ($code)';
}

/// Server ne mana kiya to apni wajah bhi likhta hai: {"value":"max_concurrent_downloads", ...}. Wo parho.
Future<String> refusalOf(Response<ResponseBody> r) async {
  try {
    final b = <int>[];
    await for (final c in r.data!.stream.timeout(const Duration(seconds: 5))) {
      b.addAll(c);
      if (b.length > 4000) break;
    }
    final j = jsonDecode(utf8.decode(b, allowMalformed: true));
    if (j is Map) return '${j['value'] ?? j['error'] ?? ''}';
  } catch (_) {}
  return '';
}

/// Wo wajah jis mein dobara khatkhatana bekaar hai (aur site mazeed rokti hai). Warna null.
String? finalRefusal(String v) {
  if (v.contains('captcha')) {
    return 'Is site ne captcha maanga hai (bohat dafa download ki koshish hui). Website par ye file khol kar captcha poora '
        'karein aur wahin Download dabayein, ya 24 ghante baad ↻ dabayein.';
  }
  if (v == 'transfer_limit_exceeded' || v == 'download_limit_exceeded') {
    return 'Is site ki free download limit khatam ho gayi hai. 24 ghante baad ↻ dabayein.';
  }
  if (v == 'hotlink_detected') return 'Ye site seedha link nahi chalne deti. Website par file khol kar wahin Download dabayein.';
  if (v == 'ip_banned') return 'Is site ne aap ka net (IP) band kiya hua hai.';
  return null;
}

/// Kuch sites free users ko ek waqt mein chand hi connections deti hain (pixeldrain: 3)
int connectionsFor(String url, int want, {bool shared = false}) {
  final h = Uri.tryParse(url)?.host ?? '';
  return h.contains('pixeldrain') ? min(want, shared ? 1 : 2) : want;
}

/// Tukra [from]..[to] laa kar SEEDHA file mein us ki jagah likho. Jaise jaise data aata hai `sg.have` barhta hai:
/// net toote, Pause ho ya app maari jaye - jo aa chuka wo aa chuka. (Pehle tukra alag file mein aata tha aur
/// poora hone se pehle kuch bhi ho to 32 MB tak phenk diya jata tha.)
Future<void> fetchInto(Dio dio, String url, String file, Seg sg, int from, int to,
    {Map<String, String> headers = const {}, CancelToken? token, Duration idle = const Duration(seconds: 60), void Function()? onData,
    Duration every = const Duration(milliseconds: 800)}) async {
  final need = to - from + 1;
  // Hissa chalte chalte kaata ja sakta hai (doosra connection aage ka hissa le le): naye aakhir par ruk jao
  int last() => min(to, sg.end);
  // Pehle file kholo, phir server se maango: file na khule to server ko bekaar mein baar baar na khatkhatao
  final out = await BigFile.open(file);
  final buf = BytesBuilder(copy: true);
  var flushed = DateTime.now();
  Future<void> flush() async {
    if (buf.isEmpty) return;
    final b = buf.takeBytes();
    await out.write(b, sg.next);
    sg.have += b.length; // likhne ke BAAD
    flushed = DateTime.now();
  }

  try {
  final r = await dio.get<ResponseBody>(url,
      cancelToken: token,
      options: Options(
        responseType: ResponseType.stream,
        receiveTimeout: idle,
        validateStatus: (_) => true,
        headers: {...headers, 'Range': 'bytes=$from-$to', 'Accept-Encoding': 'identity'},
      ));
  final cr = RegExp(r'bytes\s+(\d+)-').firstMatch(r.headers.value('content-range') ?? '');
  final body = r.data!.stream;
  if (r.statusCode != 206 || cr == null || int.parse(cr.group(1)!) != from) {
    if ((r.statusCode ?? 0) >= 400) {
      r.extra['say'] = await refusalOf(r);
      throw DioException.badResponse(statusCode: r.statusCode!, requestOptions: r.requestOptions, response: r);
    }
    unawaited(body.listen(null, onError: (_) {}).cancel());
    throw NoRange(r.statusCode ?? 0);
  }
  // Kuch server "X-Y" ka aakhir nazarandaz kar ke file ke aakhir tak bhejte hain: zaroorat poori hote hi band
  final len = int.tryParse(r.headers.value('content-length') ?? '') ?? -1;
  try {
    await for (final b in body.timeout(idle)) {
      final n = min(b.length, last() - sg.next - buf.length + 1);
      if (n > 0) {
        buf.add(n == b.length ? b : Uint8List.sublistView(b, 0, n));
        final full = sg.next + buf.length > last();
        if (full || buf.length >= 1 << 20 || DateTime.now().difference(flushed) >= every) await flush();
        onData?.call();
      }
      if (sg.next + buf.length > last() && (len != need || last() < to)) break;
    }
  } finally {
    await flush(); // connection toota ho to bhi jo aa chuka wo rakho
  }
  } finally {
    await out.close();
  }
  if (sg.next <= last()) throw const SocketException('Rabta beech mein toot gaya');
}

/// Storage bharne par aakhri likha hua data kabhi disk tak nahi pahunchta (wahan khaali zero reh jate hain).
/// Har hisse ka aakhri [back] dekho: jahan se poora 4 KB zero ho, wahin se dobara utaaro.
Future<void> trimHoles(File f, Iterable<Seg> segs, {int back = 32 << 20}) async {
  final raf = await f.open();
  try {
    for (final s in segs) {
      var at = max(s.start, s.next - back);
      at = min(s.next, (at + 4095) & ~4095);
      await raf.setPosition(at);
      while (at < s.next) {
        final b = await raf.read(min(1 << 20, s.next - at));
        if (b.isEmpty) break;
        var hole = -1;
        for (var p = 0; p < b.length && hole < 0; p += 4096) {
          final e = min(p + 4096, b.length);
          var i = p;
          while (i < e && b[i] == 0) {
            i++;
          }
          if (i == e) hole = p;
        }
        if (hole >= 0) {
          s.have = at + hole - s.start;
          break;
        }
        at += b.length;
      }
    }
  } finally {
    await raf.close();
  }
}

/// Naqsha (.parts) likhne wala: ek waqt mein ek hi likhai, aur pehle alag file phir naam badal kar -
/// app beech mein maari jaye to bhi purana naqsha salamat rahe (warna download zero se).
class PlanSaver {
  final File file;
  final String Function() data;
  Future<void>? _run;
  bool _again = false;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  PlanSaver(this.file, this.data);

  /// Data aate waqt: har [every] mein ek dafa
  void tick([Duration every = const Duration(milliseconds: 1500)]) {
    if (_run == null && DateTime.now().difference(_last) >= every) save();
  }

  Future<void> save() {
    if (_run != null) {
      _again = true;
      return _run!;
    }
    return _run = () async {
      try {
        do {
          _again = false;
          _last = DateTime.now();
          final t = File('${file.path}.tmp');
          await t.writeAsString(data());
          await t.rename(file.path);
        } while (_again);
      } catch (_) {
      } finally {
        _run = null;
      }
    }();
  }

  static Future<bool> readable(File f) async {
    try {
      return jsonDecode(await f.readAsString()) is Map;
    } catch (_) {
      return false;
    }
  }
}

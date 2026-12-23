import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/services/seg_fetch.dart';
import 'package:nexgrab/services/seg_plan.dart';

const total = 3 * 1024 * 1024 + 123, chunk = 256 * 1024;
final blob = Uint8List.fromList(List.generate(total, (i) => (i * 31 + (i >> 8) * 7) & 255));

/// Kharab server: beech mein connection torta hai, zyada connections par 403, kabhi range ka aakhir nazarandaz
class Bad {
  late HttpServer s;
  int now = 0, limit = 99, breakEvery = 0, n = 0;
  bool ignoreEnd = false, noRange = false, dead = false;
  Duration slow = const Duration(milliseconds: 2);
  String get url => 'http://127.0.0.1:${s.port}/f.bin';
  Future<void> start() async {
    s = await HttpServer.bind('127.0.0.1', 0);
    s.listen((q) async {
      final id = ++n;
      final r = q.response;
      if (dead || now >= limit) {
        r.statusCode = 403;
        await r.close();
        return;
      }
      now++;
      try {
        final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(q.headers.value('range')!)!;
        final a = noRange ? 0 : int.parse(m.group(1)!);
        final b = ignoreEnd || noRange ? total - 1 : int.parse(m.group(2)!);
        r.statusCode = noRange ? 200 : 206;
        if (!noRange) r.headers.set('content-range', 'bytes $a-$b/$total');
        r.contentLength = b - a + 1;
        final cut = breakEvery > 0 && id % breakEvery == 0 ? a + (b - a) ~/ 2 : null;
        for (var i = a; i <= b; i += 16384) {
          if (cut != null && i >= cut) {
            (await r.detachSocket(writeHeaders: false)).destroy();
            return;
          }
          r.add(Uint8List.sublistView(blob, i, min(b + 1, i + 16384)));
          await r.flush();
          await Future.delayed(slow);
        }
        await r.close();
      } catch (_) {
      } finally {
        now--;
      }
    });
  }
}

void main() {
  late Bad srv;
  late Directory dir;
  late File data, parts;
  final dio = Dio();
  String f(int i) => 'p$i';

  setUp(() async {
    srv = Bad();
    await srv.start();
    dir = await Directory.systemTemp.createTemp('nx');
    data = File('${dir.path}/a.nxpart');
    parts = File('${dir.path}/a.parts');
    final raf = await data.open(mode: FileMode.write);
    await raf.truncate(total);
    await raf.close();
  });
  tearDown(() async {
    await srv.s.close(force: true);
    await dir.delete(recursive: true);
  });

  Future<void> go(SegPlan p, {CancelToken? token, PlanSaver? saver, int workers = 4}) => p.run(workers, (s, a, b) async {
        final had = s.have;
        try {
          await fetchInto(dio, srv.url, data.path, s, a, b,
              token: token, idle: const Duration(seconds: 5), onData: () => saver?.tick(const Duration(milliseconds: 20)));
        } catch (e) {
          if (token?.isCancelled ?? false) rethrow;
          final code = e is DioException ? e.response?.statusCode : e is NoRange ? 403 : 0;
          if (code == 403) throw SegDrop(e);
          if (s.have == had) await Future.delayed(const Duration(milliseconds: 5));
        }
      }, rest: (_) => const Duration(milliseconds: 30));

  test('connection beech mein tootein: file poori aur byte-byte sahi, kuch dobara nahi', () async {
    srv.breakEvery = 3;
    final p = SegPlan.fresh(total, 4, chunk, f);
    await go(p);
    expect(p.complete, isTrue);
    expect(await data.readAsBytes(), blob);
  });

  test('server range ka aakhir nazarandaz kare to bhi file sahi', () async {
    srv.ignoreEnd = true;
    final p = SegPlan.fresh(total, 4, chunk, f);
    await go(p);
    expect(await data.readAsBytes(), blob);
  });

  test('app beech mein maari jaye: adhoora tukra bhi mehfooz, naye sire se kholne par wahin se', () async {
    srv.slow = const Duration(milliseconds: 10);
    final p = SegPlan.fresh(total, 4, chunk, f);
    final saver = PlanSaver(parts, p.toJson);
    final token = CancelToken();
    await saver.save(); // app bhi shuru mein naqsha likhti hai
    // Koi tukra (256 KB) poora hone se pehle hi rok do
    Timer.periodic(const Duration(milliseconds: 5), (t) {
      if (p.received > 500 * 1024) {
        t.cancel();
        token.cancel('kill');
      }
    });
    await expectLater(go(p, token: token, saver: saver), throwsA(anything));
    expect(p.segs.every((s) => s.have < chunk), isTrue, reason: 'koi tukra poora nahi hona chahiye tha');
    // Disk par jo naqsha hai (save() ke baghair, jaise app achanak mari)
    final back = SegPlan.fromJson(await parts.readAsString(), total, chunk, f, (_) => 0)!;
    expect(back.received, greaterThan(50 * 1024), reason: 'pehle yahan 0 hota tha');
    final bytes = await data.readAsBytes();
    for (final s in back.segs) {
      expect(bytes.sublist(s.start, s.next), blob.sublist(s.start, s.next));
    }
    srv.slow = Duration.zero;
    await go(back);
    expect(await data.readAsBytes(), blob);
  });

  test('server sirf 3 connections de: ruke hue wapas aate hain, had barhe to 8 chalte hain', () async {
    srv.limit = 3;
    srv.slow = const Duration(milliseconds: 8);
    final p = SegPlan.fresh(total, 8, chunk ~/ 4, f);
    var top = 0;
    Timer(const Duration(milliseconds: 250), () => srv.limit = 99);
    final t = Timer.periodic(const Duration(milliseconds: 10), (_) => top = max(top, srv.now));
    await go(p, workers: 8);
    t.cancel();
    expect(await data.readAsBytes(), blob);
    expect(top, greaterThan(5), reason: 'pehle ruka hua connection kabhi wapas nahi aata tha');
  });

  test('link khatam (sab 403) ya range band: ruk jaye, aaya hua data waisa hi', () async {
    final p = SegPlan.fresh(total, 4, chunk, f);
    Timer.periodic(const Duration(milliseconds: 2), (t) {
      if (p.received > chunk) {
        t.cancel();
        srv.dead = true;
      }
    });
    await expectLater(go(p), throwsA(isA<SegStalled>()));
    expect(p.received, greaterThan(chunk));
    srv
      ..dead = false
      ..noRange = true;
    final before = p.received;
    await expectLater(go(p), throwsA(isA<SegStalled>()));
    expect(p.received, before);
    srv.noRange = false;
    await go(p);
    expect(await data.readAsBytes(), blob);
  });
}

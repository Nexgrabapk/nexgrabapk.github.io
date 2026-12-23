import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/services/big_file.dart';
import 'package:nexgrab/services/seg_fetch.dart';
import 'package:nexgrab/services/seg_plan.dart';

const total = 3 * 1024 * 1024 + 123, chunk = 256 * 1024;
final blob = Uint8List.fromList(List.generate(total, (i) => (i * 31 + (i >> 8) * 7) & 255));

/// Kharab server: beech mein connection torta hai, zyada connections par 403, kabhi range ka aakhir nazarandaz
class Bad {
  late HttpServer s;
  int now = 0, refused = 0, limit = 99, breakEvery = 0, n = 0;
  bool ignoreEnd = false, noRange = false, dead = false;
  Duration slow = const Duration(milliseconds: 2);
  String get url => 'http://127.0.0.1:${s.port}/f.bin';
  Future<void> start() async {
    s = await HttpServer.bind('127.0.0.1', 0);
    s.listen((q) async {
      final id = ++n;
      final r = q.response;
      if (dead || now >= limit) {
        refused++;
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
              token: token, idle: const Duration(seconds: 5), every: Duration.zero, onData: () => saver?.tick(const Duration(milliseconds: 20)));
        } catch (e) {
          if (token?.isCancelled ?? false) rethrow;
          final code = e is DioException ? e.response?.statusCode : e is NoRange ? 403 : 0;
          if (code == 403) throw SegDrop(e);
          if (s.have == had) await Future.delayed(const Duration(milliseconds: 5));
        }
      }, rest: (_, __) => const Duration(milliseconds: 30));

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

  test('sakht server (2 connections): dono chalte rahein, server ko baar baar na khatkhataye, file sahi', () async {
    srv.limit = 2;
    srv.slow = const Duration(milliseconds: 6);
    // span 0 = poora hissa ek request mein, chalte chalte kaatna bhi
    final p = SegPlan.fresh(total, 4, chunk ~/ 2, f, span: 0);
    await p.run(4, (s, a, b) async {
      try {
        await fetchInto(dio, srv.url, data.path, s, a, b);
      } on DioException catch (e) {
        throw SegDrop(e);
      }
    }, rest: (_, all) => Duration(milliseconds: all ? 50 : 400));
    expect(await data.readAsBytes(), blob);
    expect(srv.refused, lessThan(8), reason: 'v2.0.5 yahan server ko lagatar khatkhatata tha');
    expect(srv.n, lessThan(25), reason: 'requests kam honi chahiye');
  });

  test('user ruk jaye jab sab connections aaram mein hon: foran ruke', () async {
    srv.dead = true;
    final token = CancelToken();
    final p = SegPlan.fresh(total, 4, chunk, f, span: 0);
    Timer(const Duration(milliseconds: 200), () => token.cancel('user'));
    final w = Stopwatch()..start();
    await expectLater(
        p.run(4, (s, a, b) async => throw SegDrop('403'), rest: (_, __) => const Duration(minutes: 5), stop: token.whenCancel),
        throwsA(isA<DioException>()));
    expect(w.elapsed.inSeconds, lessThan(3));
  });

  test('storage bharne se reh gaye khaali tukre pakre jate hain, theek hissa nahi chhera jata', () async {
    final f = File('${(await Directory.systemTemp.createTemp('h')).path}/x');
    final b = Uint8List(400000)..fillRange(0, 400000, 7);
    b.fillRange(120 * 1024, 200000, 0); // pehle hisse ka aakhir disk tak nahi pahuncha
    await f.writeAsBytes(b);
    final one = Seg(0, 199999, 'a', have: 200000), two = Seg(200000, 399999, 'b', have: 150001);
    await trimHoles(f, [one, two]);
    expect(one.have, 120 * 1024);
    expect(two.have, 150001);
  });

  test('403 ki asal wajah parhi jati hai; pixeldrain par connections kam', () async {
    final srv = await HttpServer.bind('127.0.0.1', 0);
    srv.listen((r) {
      r.response.statusCode = 403;
      r.response.write('{"success":false,"value":"ip_download_limited_captcha_required"}');
      r.response.close();
    });
    Object? got;
    try {
      await fetchInto(Dio(), 'http://127.0.0.1:${srv.port}/x', '/dev/null', Seg(0, 9, 'a'), 0, 9);
    } catch (e) {
      got = e;
    }
    await srv.close(force: true);
    final say = (got as DioException).response!.extra['say'] as String;
    expect(finalRefusal(say), contains('captcha'));
    expect(finalRefusal('max_concurrent_downloads'), isNull);
    expect(connectionsFor('https://pixeldrain.dev/api/file/abc', 8), 2);
    expect(connectionsFor('https://example.com/a.zip', 8), 8);
  });

  test('2 GB aur 4 GB se bari file: dobara khulti hai, sahi jagah likhti hai, baqi data nahi mitta', () async {
    final d = await Directory.systemTemp.createTemp('big');
    final f = File('${d.path}/x');
    const size = 5000000000;
    var b = await BigFile.open(f.path);
    await b.truncate(size);
    await b.write(Uint8List.fromList([1, 2, 3]), 10);
    await b.close();
    b = await BigFile.open(f.path); // resume
    await b.write(Uint8List.fromList([4, 5, 6]), 2300000000);
    await b.write(Uint8List.fromList([7, 8, 9]), size - 3);
    await b.close();
    expect(await f.length(), size);
    final r = await f.open();
    for (final (at, v) in [(10, [1, 2, 3]), (2300000000, [4, 5, 6]), (size - 3, [7, 8, 9])]) {
      await r.setPosition(at);
      expect(await r.read(3), v);
    }
    await r.close();
    await d.delete(recursive: true);
    await expectLater(BigFile.open('/nahi/hai/x'), throwsA(isA<FileSystemException>()));
  });

  group('ek dafa wala link / hisson ke baghair server', () {
    late HttpServer s;
    late Directory d;
    var hits = 0;
    setUp(() async {
      hits = 0;
      d = await Directory.systemTemp.createTemp('st');
      s = await HttpServer.bind('127.0.0.1', 0);
    });
    tearDown(() async {
      await s.close(force: true);
      await d.delete(recursive: true);
    });
    Future<Response<ResponseBody>> ask(String range) => dio.get<ResponseBody>('http://127.0.0.1:${s.port}/a.zip',
        options: Options(responseType: ResponseType.stream, headers: {'Range': range}));

    test('pehla jawab hi file ban jata hai: server ko dobara request nahi', () async {
      s.listen((r) async {
        if (++hits > 1) {
          (await r.response.detachSocket(writeHeaders: false)).destroy(); // link kharch ho gaya
          return;
        }
        r.response.contentLength = blob.length; // 200, range ka lihaz nahi
        r.response.add(blob);
        await r.response.close();
      });
      final (p, n) = await streamInto(dio, 'http://127.0.0.1:${s.port}/a.zip', (_) => '${d.path}/a.zip', first: await ask('bytes=0-'));
      expect((n, hits), (blob.length, 1));
      expect(await File('$p.nxpart').readAsBytes(), blob);
    });

    test('hisson wala server: pehla jawab pehle hisse mein lagta hai', () async {
      final f = '${d.path}/b';
      final r = Response<ResponseBody>(
          requestOptions: RequestOptions(),
          statusCode: 206,
          headers: Headers.fromMap({'content-range': ['bytes 0-${total - 1}/$total'], 'content-length': ['$total']}),
          data: ResponseBody(Stream.fromIterable([for (var i = 0; i < total; i += 5000) Uint8List.sublistView(blob, i, min(total, i + 5000))]), 206));
      final sg = Seg(0, 99999, 'a');
      await fetchInto(dio, 'http://127.0.0.1:1/nahi', f, sg, 0, 99999, first: r);
      expect(sg.done, true);
      expect(await File(f).readAsBytes(), blob.sublist(0, 100000));
    });

    test('beech mein toote: wahin se dobara', () async {
      s.listen((r) async {
        final from = int.parse(RegExp(r'(\d+)-').firstMatch(r.headers.value('range') ?? '0-')!.group(1)!);
        final cut = ++hits < 3;
        r.response.statusCode = 206;
        r.response.headers.set('content-range', 'bytes $from-${total - 1}/$total');
        r.response.contentLength = total - from;
        final sock = await r.response.detachSocket();
        sock.add(cut ? blob.sublist(from, from + 1000000) : blob.sublist(from));
        await sock.flush();
        await sock.close();
      });
      final (p, _) = await streamInto(dio, 'http://127.0.0.1:${s.port}/a.zip', (_) => '${d.path}/a.zip', pause: Duration.zero);
      expect(await File('$p.nxpart').readAsBytes(), blob);
      expect(hits, 3);
    });

    test('file ki jagah web page: saaf baat, html ko zip bana kar save nahi', () async {
      s.listen((r) async {
        r.response.headers.contentType = ContentType.html;
        r.response.write('<html>expired</html>');
        await r.response.close();
      });
      await expectLater(streamInto(dio, 'http://127.0.0.1:${s.port}/a.zip', (_) => '${d.path}/a.zip'), throwsA(isA<PageNotFile>()));
    });
  });
}

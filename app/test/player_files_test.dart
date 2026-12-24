import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/services/archive_files.dart';
import 'package:nexgrab/services/downloads.dart';
import 'package:nexgrab/services/media_date.dart';

Uint8List box(String t, List<int> d) =>
    Uint8List.fromList([...(ByteData(4)..setUint32(0, d.length + 8)).buffer.asUint8List(), ...latin1.encode(t), ...d]);

void main() {
  late Directory d;
  setUp(() async => d = await Directory.systemTemp.createTemp('pf'));
  tearDown(() => d.delete(recursive: true));

  test('MP4 ke andar ki purani tareekh aaj ki ho jati hai, baqi file waisi hi', () async {
    for (final v1 in [false, true]) {
      final head = List.filled(v1 ? 32 : 24, 0)..[0] = v1 ? 1 : 0;
      final before = [...box('ftyp', [1, 2, 3, 4]), ...box('mdat', List.filled(5000, 9))];
      final all = [...before, ...box('moov', [...box('mvhd', [...head, 7, 7]), ...box('trak', [5, 5])])];
      final f = File('${d.path}/$v1.mp4');
      await f.writeAsBytes(all);
      final now = DateTime.utc(2026, 12, 24, 14, 30);
      expect(await MediaDate.stampNow(f.path, now: now), true);
      final got = await f.readAsBytes();
      final want = now.millisecondsSinceEpoch ~/ 1000 + 2082844800, at = before.length + 8 + 8 + 4;
      final b = ByteData.sublistView(got);
      expect([b.getUint32(at + (v1 ? 4 : 0)), b.getUint32(at + (v1 ? 12 : 4))], [want, want]);
      expect(got.length, all.length);
      for (var i = 0; i < all.length; i++) {
        if (i < at || i >= at + (v1 ? 16 : 8)) expect(got[i], all[i]);
      }
    }
    final k = File('${d.path}/kharab.mp4');
    await k.writeAsBytes(List.filled(300, 0));
    expect(await MediaDate.stampNow(k.path), false);
  });

  test('ZIP: list, seedha chalana (range) aur dabi hui file nikalna', () async {
    final r = Random(3);
    final vid = Uint8List.fromList([for (var i = 0; i < 700000; i++) r.nextInt(256)]);
    final txt = utf8.encode('salaam ' * 90000);
    final z = Archive()
      ..addFile(ArchiveFile('Show/Qist 1.mkv', vid.length, vid)..compress = false)
      ..addFile(ArchiveFile('Show/قسط.txt', txt.length, txt));
    final p = '${d.path}/a.zip';
    await File(p).writeAsBytes(ZipEncoder().encode(z)!);
    final arc = ArchiveFiles(p);
    final l = await arc.list();
    expect([for (final e in l) (e.name, e.size, e.direct)], [('Qist 1.mkv', vid.length, true), ('قسط.txt', txt.length, false)]);

    final s = await ZipStream.open(p, l);
    final c = HttpClient();
    Future<(int, List<int>)> get(String? range, [String? url]) async {
      final q = await c.getUrl(Uri.parse(url ?? s.urls.first));
      if (range != null) q.headers.set('Range', range);
      final a = await q.close();
      return (a.statusCode, [for (final x in await a.toList()) ...x]);
    }

    Future<void> same(Future<(int, List<int>)> g, int code, List<int> want) async {
      final (a, b) = await g;
      expect(a, code);
      expect(b, want);
    }

    await same(get(null), 200, vid);
    await same(get('bytes=1000-1999'), 206, vid.sublist(1000, 2000));
    await same(get('bytes=699000-'), 206, vid.sublist(699000));
    expect((await get('bytes=9999999-')).$1, 416);
    expect((await get(null, '${Uri.parse(s.urls.first).origin}/kuch')).$1, 404);
    c.close(force: true);
    await s.close();

    for (final (e, want) in [(l[0], vid), (l[1], txt)]) {
      await arc.extract(e, '${d.path}/out');
      expect(await File('${d.path}/out').readAsBytes(), want);
    }
    await File(p).writeAsBytes((await File(p).readAsBytes()).sublist(0, 300000));
    await expectLater(ArchiveFiles(p).list(), throwsException);
  });

  test('archive ke andar ka naam folder se bahar nahi ja sakta', () {
    expect(const ArcEntry('../../etc/x.mp4', 1).name, 'x.mp4');
    expect(Downloads.safeName('a:b*c?.mp4'), 'a b c.mp4');
    expect([isVideo('A.AVI'), isAudio('b.flac'), isArchive('c.RAR'), isMedia('d.pdf')], [true, true, true, false]);
  });
}

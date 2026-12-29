import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/services/archive_files.dart';

/// Chhoti ZIP (bina dabaye) khud banao
Uint8List zip(Map<String, List<int>> files) {
  final o = BytesBuilder(), dir = BytesBuilder();
  void le(BytesBuilder b, int v, int n) => b.add([for (var i = 0; i < n; i++) (v >> (8 * i)) & 255]);
  files.forEach((name, d) {
    final at = o.length, n = name.codeUnits;
    void common(BytesBuilder b) {
      le(b, 20, 2); le(b, 0, 2); le(b, 0, 2); le(b, 0, 4); le(b, 0, 4);
      le(b, d.length, 4); le(b, d.length, 4); le(b, n.length, 2); le(b, 0, 2);
    }

    le(o, 0x04034b50, 4);
    common(o);
    o..add(n)..add(d);
    le(dir, 0x02014b50, 4);
    le(dir, 20, 2);
    common(dir);
    le(dir, 0, 2); le(dir, 0, 2); le(dir, 0, 2); le(dir, 0, 4); le(dir, at, 4);
    dir.add(n);
  });
  final at = o.length, d = dir.toBytes();
  o.add(d);
  le(o, 0x06054b50, 4); le(o, 0, 4); le(o, files.length, 2); le(o, files.length, 2); le(o, d.length, 4); le(o, at, 4); le(o, 0, 2);
  return o.toBytes();
}

void main() {
  late Directory d;
  setUp(() => d = Directory.systemTemp.createTempSync('nxz'));
  tearDown(() => d.deleteSync(recursive: true));
  final video = List.generate(300000, (i) => (i * 7) & 255);
  Future<String> go(String name, List<int> b) async {
    final f = File('${d.path}/$name')..writeAsBytesSync(b);
    return ArchiveFiles.openVideoZip(f.path, (n) => '${d.path}/$n');
  }

  test('asal mein video thi, sirf naam mein .zip: naam theek', () async {
    final p = await go('Meri Film (2026) 480p [www.site.Com].mkv.zip', [0x1a, 0x45, 0xdf, 0xa3, ...video]);
    expect(p, endsWith('Meri Film (2026) 480p [www.site.Com].mkv'));
    expect(d.listSync().length, 1);
    expect(File(p).lengthSync(), 300004);
  });

  test('waqai ZIP jis mein ek video: video nikli, ZIP hati', () async {
    final p = await go('Film.mkv.zip', zip({'folder/Film.mkv': video, 'parho.txt': [1, 2, 3]}));
    expect(p, '${d.path}/Film.mkv');
    expect(File(p).readAsBytesSync(), video);
    expect(d.listSync().length, 1);
  });

  test('aam ZIP, kai videos wali ZIP aur kharab ZIP ko nahi chherta', () async {
    expect(ArchiveFiles.videoZip('/a/mera kaam.zip'), isFalse);
    expect(ArchiveFiles.videoZip('/a/Film.MKV.ZIP'), isTrue);
    var p = await go('Drama.mkv.zip', zip({'1.mkv': video, '2.mkv': video}));
    expect(p, endsWith('.mkv.zip'));
    p = await go('Toota.mp4.zip', [0x50, 0x4b, 3, 4, ...video]);
    expect(p, endsWith('.mp4.zip'));
    expect(File(p).lengthSync(), 300004);
  });
}

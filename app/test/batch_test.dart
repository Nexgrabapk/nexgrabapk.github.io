import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/services/api.dart';
import 'package:nexgrab/services/batch.dart';
import 'package:nexgrab/services/downloads.dart';
import 'package:nexgrab/services/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Har link ki details [ms] mein. Wapas: (ek waqt mein sab se zyada, kul waqt)
Future<(int, int)> run(List<String> links, {int ms = 300, int Function()? busy}) async {
  SharedPreferences.setMockInitialValues({'maxParallel': 4});
  await Settings.init();
  final b = Batch.I..rows.clear();
  b.add(links);
  var n = 0, top = 0;
  b.fetch = (u) async {
    top = max(top, ++n);
    await Future.delayed(Duration(milliseconds: ms));
    n--;
    return VideoInfo(url: u, title: u, thumbnail: '', uploader: '', duration: '', platform: 'Web', qualities: const [Quality('best', 'Best')]);
  };
  b.begin = (i, q) => i.url;
  b.busy = busy ?? () => 0;
  final t = Stopwatch()..start();
  await b.start();
  return (top, t.elapsedMilliseconds);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('list: setting jitne links ek saath, YouTube 2', () async {
    final (top, ms) = await run([for (var i = 0; i < 8; i++) 'https://a.b/$i']);
    expect(top, 4);
    expect(ms, lessThan(8 * 300)); // ek ek kar ke 2.4 second lagte
    expect(Batch.I.count(RowState.ok), 8);
    expect((await run([for (var i = 0; i < 4; i++) 'https://www.youtube.com/watch?v=$i'])).$1, 2);
  });

  test('list: YouTube 4 chal rahi hon to bas ek aage, baqi sites na rukein', () async {
    var busy = 5;
    Future.delayed(const Duration(seconds: 2), () => busy = 0);
    final f = run(['https://youtu.be/1', 'https://a.b/1', 'https://a.b/2'], ms: 100, busy: () => busy);
    await Future.delayed(const Duration(seconds: 1));
    expect([for (final r in Batch.I.rows.take(3)) r.state], [RowState.idle, RowState.ok, RowState.ok]);
    await f;
    expect(Batch.I.count(RowState.ok), 3);
  });

  test('har download ka number alag', () => expect({for (var i = 0; i < 5000; i++) Downloads.newId()}.length, 5000));

  test('purane tukre: sirf isi file ke hatein', () async {
    final d = await Directory.systemTemp.createTemp('nx');
    for (final n in ['a (1).mp4', 'a (1).mp4.part0', 'a (1).mp4.part12.t', 'a (1).mp4.parts', 'a (1).mp4.parts.tmp', 'a (1).mp4.nxpart', 'a (2).mp4.part0', 'xa (1).mp4.nxpart']) {
      await File('${d.path}/$n').writeAsString('1');
    }
    await Downloads.clearParts('${d.path}/a (1).mp4');
    expect({for (final f in d.listSync()) f.path.split(RegExp(r'[\\/]')).last}, {'a (1).mp4', 'a (2).mp4.part0', 'xa (1).mp4.nxpart'});
    await d.delete(recursive: true);
  });

  test('yt-dlp connections kai files mein bant jate hain', () {
    expect([for (final n in [1, 2, 4]) Downloads.ytConns(16, n)], [16, 8, 4]);
    expect(Downloads.ytConns(2, 4), 2);
  });

  test('text se links: tarteeb, dohraye nahi, aas paas ka text nahi', () {
    expect(Batch.linksIn('1) https://a.b/x\nyaar ye dekho https://c.d/y?z=1,2 aur https://a.b/x, bas'), ['https://a.b/x', 'https://c.d/y?z=1,2']);
  });

  test('CSV', () {
    final l = Batch.linksInFile('a.csv', utf8.encode('Naam,Link\nEk,https://a.b/1,720\n"Do, teen","https://a.b/2?x=1,2"\n'));
    expect(l, ['https://a.b/1', 'https://a.b/2?x=1,2']);
  });

  test('Excel: khaane, chhupe hyperlink, schema ke links nahi', () {
    final z = Archive();
    void f(String n, String x) {
      final d = utf8.encode(x);
      z.addFile(ArchiveFile(n, d.length, d));
    }

    f('xl/sharedStrings.xml', '<sst xmlns="http://schemas.openxmlformats.org/x"><si><t>Naam</t></si><si><r><t>https://a.b/</t></r><r><t xml:space="preserve">2?p=1&amp;q=2</t></r></si></sst>');
    f('xl/worksheets/sheet1.xml', '<worksheet xmlns="http://schemas.openxmlformats.org/y"><row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1"/>'
        '<c r="C1" t="inlineStr"><is><t>https://a.b/1</t></is></c></row><row r="2"><c r="A2" s="3" t="s"><v>1</v></c></row></worksheet>');
    f('xl/worksheets/_rels/sheet1.xml.rels', '<Relationships xmlns="http://schemas.openxmlformats.org/z"><Relationship Id="r1" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" Target="https://a.b/3" TargetMode="External"/></Relationships>');
    expect(Batch.linksInFile('list.xlsx', ZipEncoder().encode(z)!), ['https://a.b/1', 'https://a.b/2?p=1&q=2', 'https://a.b/3']);
    expect(() => Batch.linksInFile('purani.xls', [0xd0, 0xcf, 0x11, 0xe0]), throwsException);
  });

  test('quality: chahi hui, warna us se neeche wali', () {
    const qs = [Quality('ytdlp:best', 'Best'), Quality('ytdlp:1080', '1080p'), Quality('ytdlp:480', '480p'), Quality('ytdlp:audio', 'MP3 Audio')];
    expect([for (final w in ['best', '1080', '720', '360', 'audio']) Batch.pick(qs, w).label], ['Best', '1080p', '480p', '480p', 'MP3 Audio']);
    expect(Batch.pick(const [Quality('original', 'Original file')], '720').id, 'original');
  });
}

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/services/api.dart';
import 'package:nexgrab/services/batch.dart';

void main() {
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

// Sirf Windows test ke liye (release mein nahi)
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:nexgrab/desktop/pc_dialogs.dart';
import 'package:nexgrab/desktop/win_open.dart';
import 'package:nexgrab/main.dart' as app;
import 'package:nexgrab/services/api.dart';
import 'package:nexgrab/services/downloads.dart';

final _f = File(Platform.environment['NXLOG'] ?? 'nx.log');
void log(String s) => _f.writeAsStringSync('$s\n', mode: FileMode.append, flush: true);

String pdf() {
  const t = 'BT /F1 28 Tf 60 700 Td (NexGrab test PDF) Tj ET';
  return '%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n'
      '3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>endobj\n'
      '4 0 obj<</Length ${t.length}>>stream\n$t\nendstream endobj\n5 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>endobj\ntrailer<</Root 1 0 R>>\n';
}

Future<void> main(List<String> args) async {
  await app.main(['--hidden']);
  if (Platform.environment['NXWIN'] != null) return;
  Future<void> wait(int s) => Future.delayed(Duration(seconds: s));
  final s = await HttpServer.bind('127.0.0.1', 0);
  s.listen((r) async {
    final b = utf8.encode(pdf());
    r.response.headers.contentType = ContentType('application', 'octet-stream');
    r.response.contentLength = b.length;
    if (r.method != 'HEAD') r.response.add(b);
    await r.response.close();
  });
  Future<DownloadItem> get(String name) async {
    final d = Downloads.I.start(
        VideoInfo(url: 'http://127.0.0.1:${s.port}/${Uri.encodeComponent(name)}', title: name, thumbnail: '', uploader: '', duration: '', platform: 'File', qualities: []),
        const Quality('original', 'Original file'));
    for (var i = 0; i < 30 && d.status != DlStatus.done; i++) {
      await wait(1);
    }
    log('utri: ${d.status.name} ${d.path} ${d.error}');
    await wait(6); // Download complete window
    return d;
  }

  try {
    await wait(3);
    final a = await get('Report, 2026 (final).pdf');
    log('SHOT ask');
    await wait(3);
    // Purana tareeqa: masla pehle dikhao
    final old = a.path.replaceFirst(RegExp(r'\\(?=[^\\]+$)'), '/');
    await Process.start('explorer.exe', ['/select,', old]);
    await wait(6);
    log('DEKHO purana folder ($old)');
    await wait(3);
    log('SAAF');
    await wait(3);
    await Process.start('explorer.exe', [old]);
    await wait(6);
    log('DEKHO purana Open');
    await wait(3);
    log('SAAF');
    await wait(3);
    log('KEYS {TAB}{TAB}{ENTER}');
    await wait(8);
    log('DEKHO naya Open folder');
    log('SHOT teen');
    await wait(4);
    log('SAAF');
    await wait(3);
    PcDialogs.openFolder(old);
    await wait(6);
    log('DEKHO naya, purani list wali file (/ ke sath)');
    await wait(3);
    log('SAAF');
    await get('Kitab No 2 Report.pdf');
    log('KEYS {ENTER}');
    await wait(14);
    log('DEKHO naya Open PDF, default=${WinOpen.appFor(a.path)}');
    log('SHOT limit');
    await wait(5);
    await get('Ahmed & Co #1.rar');
    log('KEYS {ENTER}');
    await wait(8);
    log('DEKHO naya Open RAR, default=[${WinOpen.appFor('x.rar')}]');
    log('SHOT done');
    await wait(5);
    log('ghayab file: ${WinOpen.open(r'C:\nahi\hai.pdf')} | ${WinOpen.reveal(r'C:\nahi\hai.pdf')}');
  } catch (e, t) {
    log('GHALTI $e\n$t');
  }
  log('KHATAM');
  await wait(3);
  exit(0);
}

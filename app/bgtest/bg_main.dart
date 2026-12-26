// Sirf emulator test ke liye (release APK mein nahi)
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nexgrab/desktop/pc_dialogs.dart';
import 'package:nexgrab/main.dart' as app;
import 'package:nexgrab/screens/downloads_screen.dart';
import 'package:nexgrab/screens/open_file.dart';
import 'package:nexgrab/services/api.dart';
import 'package:nexgrab/services/downloads.dart';
import 'package:share_plus/share_plus.dart';

// ignore: avoid_print
void log(String s) => print('NXC $s');

Future<void> main(List<String> args) async {
  await app.main(args);
  final d = Downloads.I;
  Future<void> wait(int s) => Future.delayed(Duration(seconds: s));
  Future<DownloadItem> get(String n) async {
    final i = d.start(VideoInfo(url: 'http://10.0.2.2:8099/$n', title: n, thumbnail: '', uploader: '', duration: '', platform: 'File', qualities: []),
        const Quality('original', 'Original file'));
    for (var k = 0; k < 40 && i.status != DlStatus.done; k++) {
      await wait(1);
    }
    log('$n ${i.status.name} ${i.path} ${i.error}');
    return i;
  }

  await wait(8);
  for (final n in ['parho.txt', 'k.pdf', 'z.zip', 'r.rar', 'namoona.apk']) {
    await get(n);
  }
  String path(String n) => d.items.firstWhere((e) => e.title == n).path;
  final ctx = PcDialogs.navKey.currentContext!;
  await wait(1);
  log('SHOT 1 mukammal (snackbar Install)');
  await wait(9);
  unawaited(openFile(ctx, path('z.zip'), 'z.zip'));
  await wait(2);
  log('SHOT 2 zip sawal');
  await wait(8);
  if (!ctx.mounted) return;
  Navigator.of(ctx, rootNavigator: true).pop(false);
  await wait(5);
  log('zip doosri app BACK');
  log('SHOT 3 zip doosri app BACK');
  await wait(12);
  if (!ctx.mounted) return;
  await openFile(ctx, path('namoona.apk'));
  await wait(5);
  log('SHOT 4 apk BACK');
  await wait(12);
  if (!ctx.mounted) return;
  await openPlace(ctx, path('parho.txt'));
  await wait(6);
  log('SHOT 5 folder BACK');
  await wait(12);
  log('share text: ${shareText('v').replaceAll('\n', ' / ')}');
  unawaited(Share.share('https://youtu.be/misaal'));
  await wait(7);
  log('SHOT 6 share menu BACK');
  await wait(12);
  log('KHATAM');
}

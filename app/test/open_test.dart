import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/desktop/win_open.dart';
import 'package:nexgrab/screens/downloads_screen.dart';
import 'package:nexgrab/screens/open_file.dart';
import 'package:nexgrab/services/downloads.dart';

void main() {
  test('Windows ka path: / nahi rehta, Android ka waisa hi', () {
    expect(fixPath(r'C:\Users\A B\Downloads\NexGrab/video, 1.mp4', win: true), r'C:\Users\A B\Downloads\NexGrab\video, 1.mp4');
    expect(fixPath('/storage/emulated/0/Download/a.mp4', win: false), '/storage/emulated/0/Download/a.mp4');
  });
  test('har file apni app mein', () {
    expect(openTypes('/a/App.APK'), ['application/vnd.android.package-archive']);
    expect(openTypes('/a/x.pdf'), ['application/pdf']);
    expect(openTypes('/a/x.rar').first, 'application/vnd.rar');
    expect(openTypes('/a/x.docx'), [null, '*/*']);
  });
  test('share ke sath website ka link', () => expect(shareText('Gaana'), contains('https://nexgrabapk.github.io')));
  test('PDF / HTML ki default app ka naam', () {
    expect(WinOpen.appFor(r'C:\x\a.html'), isNotEmpty);
    expect(WinOpen.appFor(r'C:\x\a.nexxq'), isEmpty);
    expect(WinOpen.open(r'C:\nahi\hai.pdf'), contains('nahi mili'));
  }, skip: !Platform.isWindows);
}

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// PC app ke andar rakhi browser extension ko user ke folder mein nikaalta hai.
class ExtensionExport {
  ExtensionExport._();

  static const _files = [
    'manifest.json',
    'background.js',
    'content.js',
    'content.css',
    'popup.html',
    'popup.css',
    'popup.js',
    'README.txt',
    'icons/icon16.png',
    'icons/icon32.png',
    'icons/icon48.png',
    'icons/icon128.png',
  ];

  static Future<String> downloadsPath() async {
    Directory? d;
    try {
      d = await getDownloadsDirectory();
    } catch (_) {}
    d ??= await getApplicationDocumentsDirectory();
    return d.path;
  }

  /// [askFolder] true ho to user se jagah poochta hai. Cancel = null.
  static Future<String?> export({required bool askFolder}) async {
    String? base;
    final dl = await downloadsPath();
    if (askFolder) {
      base = await getDirectoryPath(initialDirectory: dl, confirmButtonText: 'Yahan rakho');
      if (base == null) return null;
    } else {
      base = dl;
    }
    final sep = Platform.pathSeparator;
    final root = '$base${sep}NexGrab-Extension';
    for (final f in _files) {
      final data = await rootBundle.load('assets/extension/$f');
      final out = File('$root$sep${f.replaceAll('/', sep)}');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(data.buffer.asUint8List(), flush: true);
    }
    return root;
  }
}

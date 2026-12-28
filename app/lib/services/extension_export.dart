import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'settings.dart';

/// PC app ke andar rakhi browser extension ko user ke folder mein nikaalta hai.
class ExtensionExport {
  ExtensionExport._();

  static const _files = [
    'manifest.json',
    'background.js',
    'content.js',
    'yt-page.js',
    'yt-cap.js',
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
    final root = '$base${Platform.pathSeparator}NexGrab-Extension';
    await _write(root);
    // Yaad rakho: app update par isi folder mein naya version (extension khud reload ho jati hai)
    await Settings.prefs.setString('ext_dir', root);
    return root;
  }

  static Future<void> _write(String root) async {
    final sep = Platform.pathSeparator;
    for (final f in _files) {
      final data = await rootBundle.load('assets/extension/$f');
      final out = File('$root$sep${f.replaceAll('/', sep)}');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(data.buffer.asUint8List(), flush: true);
    }
  }

  /// App ke andar wali extension ka version (PcBridge /ping se extension ko batate hain)
  static String bundled = '';

  static String _ver(String manifest) {
    final m = RegExp(r'"version"\s*:\s*"([^"]+)"').firstMatch(manifest);
    return m?.group(1) ?? '';
  }

  /// PC app chalte hi: jis folder se extension lagi thi, us mein purana version ho to naya rakh do.
  /// Extension phir khud reload ho kar naya version chala leti hai (user ko kuch nahi karna).
  static Future<void> autoUpdate() async {
    try {
      bundled = _ver(await rootBundle.loadString('assets/extension/manifest.json'));
      final dirs = <String>{
        if ((Settings.prefs.getString('ext_dir') ?? '').isNotEmpty) Settings.prefs.getString('ext_dir')!,
        '${await downloadsPath()}${Platform.pathSeparator}NexGrab-Extension',
      };
      for (final d in dirs) {
        final mf = File('$d${Platform.pathSeparator}manifest.json');
        if (!await mf.exists()) continue;
        if (_ver(await mf.readAsString()) == bundled) continue;
        await _write(d);
      }
    } catch (_) {}
  }
}

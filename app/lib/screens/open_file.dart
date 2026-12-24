import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../desktop/pc_dialogs.dart';
import '../services/archive_files.dart';
import '../services/downloads.dart';
import 'archive_screen.dart';
import 'player_screen.dart';

/// Downloads ki baqi videos (ya gaane) bhi list mein, taake agli / pichli chale
PlayerScreen _player(String path, String title) {
  final l = [
    for (final d in Downloads.I.items)
      if (d.status == DlStatus.done && isMedia(d.path) && isVideo(d.path) == isVideo(path) && File(d.path).existsSync()) PlayItem(d.path, d.title, file: d.path)
  ];
  final i = l.indexWhere((e) => e.file == path);
  if (i >= 0) return PlayerScreen(items: l, index: i);
  return PlayerScreen(items: [PlayItem(path, title.isEmpty ? path.split(RegExp(r'[/\\]')).last : title, file: path)]);
}

void _say(BuildContext c, String t) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(t)));

/// Video / audio: apna player. ZIP / RAR: andar ki files. Baqi: phone / PC ki apni app.
Future<void> openFile(BuildContext context, String path, [String title = '']) async {
  if (path.isEmpty || !File(path).existsSync()) return _say(context, 'File nahi mili (shayad delete ho gayi)');
  // PC: Windows ki apni app, jaisa pehle tha
  final Widget? page = !Platform.isAndroid || (PlayerScreen.noGl && isVideo(path))
      ? null
      : isMedia(path)
      ? _player(path, title)
      : isArchive(path)
          ? ArchiveScreen(path: path)
          : null;
  if (page == null) return openOutside(context, path);
  await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => page));
}

Future<void> openOutside(BuildContext context, String path) async {
  if (path.isEmpty || !File(path).existsSync()) return _say(context, 'File nahi mili (shayad delete ho gayi)');
  if (Platform.isWindows) return PcDialogs.open(path);
  final r = await OpenFilex.open(path);
  if (r.type != ResultType.done && context.mounted) _say(context, 'File nahi khul saki: ${r.message}');
}

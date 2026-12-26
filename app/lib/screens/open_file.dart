import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../desktop/pc_dialogs.dart';
import '../services/archive_files.dart';
import '../services/bg.dart';
import '../services/downloads.dart';
import 'archive_screen.dart';
import 'player_screen.dart';
import '../theme.dart';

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

bool _cancelled = false;

/// ZIP / RAR: phone ki apni app (RAR, ZArchiver...) ya NexGrab ke andar hi (videos baghair nikale)
Future<bool> _inside(BuildContext context, String path) async {
  final r = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: NX.card,
    useRootNavigator: true,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: Icon(Icons.open_in_new_rounded, color: NX.cyan),
          title: Text('${extOf(path).toUpperCase()} wali app mein kholo'),
          subtitle: Text('RAR, ZArchiver, Files...', style: TextStyle(color: NX.muted, fontSize: 12)),
          onTap: () => Navigator.pop(c, false),
        ),
        ListTile(
          leading: Icon(Icons.folder_zip_rounded, color: NX.violet),
          title: const Text('NexGrab mein kholo'),
          subtitle: Text('Andar ki video baghair nikale chalao', style: TextStyle(color: NX.muted, fontSize: 12)),
          onTap: () => Navigator.pop(c, true),
        ),
      ]),
    ),
  );
  _cancelled = r == null;
  return r ?? false;
}

/// "Kholo" button file ke mutabiq
IconData openIcon(String path) => switch (extOf(path)) {
      'apk' => Icons.install_mobile_rounded,
      'pdf' => Icons.picture_as_pdf_rounded,
      _ => isMedia(path) || path.isEmpty ? Icons.play_arrow_rounded : (isArchive(path) ? Icons.folder_zip_rounded : Icons.open_in_new_rounded),
    };
String openLabel(String path) => extOf(path) == 'apk' && Platform.isAndroid ? 'Install' : 'Kholo';

/// Phone ki apps ek hi type ko alag naamon se janti hain: bari bari
List<String?> openTypes(String path) => switch (extOf(path)) {
      'apk' => ['application/vnd.android.package-archive'],
      'pdf' => ['application/pdf'],
      'zip' => ['application/zip', 'application/x-zip-compressed', 'application/octet-stream'],
      'rar' => ['application/vnd.rar', 'application/x-rar-compressed', 'application/rar', 'application/x-rar', 'application/octet-stream'],
      '7z' => ['application/x-7z-compressed', 'application/octet-stream'],
      _ => [null, '*/*'],
    };

/// Video / audio: apna player. ZIP / RAR: andar ki files. Baqi: phone / PC ki apni app.
Future<void> openFile(BuildContext context, String path, [String title = '']) async {
  if (path.isEmpty || !File(path).existsSync()) return _say(context, 'File nahi mili (shayad delete ho gayi)');
  // PC: Windows ki apni app, jaisa pehle tha
  final Widget? page = !Platform.isAndroid || (PlayerScreen.noGl && isVideo(path))
      ? null
      : isMedia(path)
      ? _player(path, title)
      : isArchive(path) && await _inside(context, path)
          ? ArchiveScreen(path: path)
          : null;
  if (_cancelled) {
    _cancelled = false;
    return;
  }
  if (!context.mounted) return;
  if (page == null) return openOutside(context, path);
  await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => page));
}

/// Phone ki Files app mein wo folder jahan file pari hai
Future<void> openPlace(BuildContext context, String path) async {
  if (path.isEmpty || !File(path).existsSync()) return _say(context, 'File nahi mili (shayad delete ho gayi)');
  if (Platform.isWindows) return PcDialogs.openFolder(path);
  final r = await Bg.openFolder(File(path).parent.path);
  if (r != 'folder' && context.mounted) _say(context, 'File yahan hai: ${path.replaceFirst('/storage/emulated/0/', 'Phone > ').replaceAll('/', ' > ')}');
}

Future<void> openOutside(BuildContext context, String path) async {
  if (path.isEmpty || !File(path).existsSync()) return _say(context, 'File nahi mili (shayad delete ho gayi)');
  if (Platform.isWindows) return PcDialogs.open(path);
  OpenResult? r;
  for (final t in openTypes(path)) {
    r = await OpenFilex.open(path, type: t);
    if (r.type != ResultType.noAppToOpen) break;
  }
  if (r == null || r.type == ResultType.done || !context.mounted) return;
  _say(context, r.type == ResultType.noAppToOpen
      ? 'Phone mein ${extOf(path).toUpperCase()} kholne wali koi app nahi. Play Store se laga lein${isArchive(path) ? ' (maslan RAR)' : ''}'
      : 'File nahi khul saki: ${r.message}');
}

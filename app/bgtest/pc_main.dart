import 'dart:async';
import 'dart:io';

import 'package:nexgrab/desktop/pc_dialogs.dart';
import 'package:nexgrab/desktop/win_ghost.dart';
import 'package:nexgrab/main.dart' as app;
import 'package:nexgrab/services/downloads.dart';

Future<void> main(List<String> args) async {
  await app.main(args.isEmpty ? ['--hidden'] : args);
  if (args.isNotEmpty) return;
  await PcDialogs.setAskBefore(false);
  await PcDialogs.setShowDoneBox(false);
  final f = File(Platform.environment['NXLOG']!), t = Stopwatch()..start();
  Timer.periodic(const Duration(milliseconds: 500), (_) {
    for (final i in Downloads.I.items) {
      f.writeAsStringSync('${(t.elapsedMilliseconds / 1000).toStringAsFixed(1)}s ${i.status.name} pct=${i.pct?.toStringAsFixed(2)} got=${i.received} win=${WinGhost.of(i.id)} ${i.error}\n', mode: FileMode.append);
    }
  });
}

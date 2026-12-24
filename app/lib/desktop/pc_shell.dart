import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:open_filex/open_filex.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'pc_dialogs.dart';
import '../services/downloads.dart';
import '../services/extension_export.dart';
import '../services/pc_bridge.dart';
import '../services/settings.dart';
import '../services/tor.dart';
import '../services/ytdlp_desktop.dart';
import '../theme.dart';

/// PC (Windows): IDM jaisa - Windows ke saath chalu, tray mein, close = chhup jao,
/// extension se download aaye to kone mein chhoti download bar.
class PcShell with WindowListener, TrayListener {
  PcShell._();
  static final PcShell I = PcShell._();

  /// true = chhoti download bar wali window
  final mini = ValueNotifier<bool>(false);

  /// Main window mein kis tab par jana hai (Shell sunta hai)
  final goTab = ValueNotifier<int>(-1);
  final grabLink = ValueNotifier<String>('');

  static const _normal = Size(1180, 780);
  bool _visible = false;
  bool _shownOnce = false;

  /// false = app pehle se chal rahi thi (us ko jaga diya), yeh copy band ho
  Future<bool> init(List<String> args) async {
    if (!await PcBridge.start()) {
      await PcBridge.pokeRunning();
      return false;
    }
    // Extension ka folder naya kar do (extension khud reload ho jayegi)
    unawaited(ExtensionExport.autoUpdate());
    await windowManager.ensureInitialized();
    windowManager.addListener(this);
    final hidden = args.contains('--hidden');
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(size: _normal, minimumSize: Size(360, 120), center: true, title: 'NexGrab'),
      () async {
        if (!hidden) await showMain();
      },
    );
    await windowManager.setPreventClose(true);

    trayManager.addListener(this);
    try {
      await trayManager.setIcon('assets/tray.ico');
      await trayManager.setToolTip('NexGrab - downloads');
      await trayManager.setContextMenu(Menu(items: [
        MenuItem(key: 'open', label: 'NexGrab kholo'),
        MenuItem(key: 'dl', label: 'Downloads'),
        MenuItem.separator(),
        MenuItem(key: 'exit', label: 'Band karo (Exit)'),
      ]));
    } catch (_) {}

    try {
      launchAtStartup.setup(appName: 'NexGrab', appPath: Platform.resolvedExecutable, args: ['--hidden']);
      if (autostart) {
        await launchAtStartup.enable();
      }
    } catch (_) {}

    PcBridge.onShow = () => showMain();
    PcBridge.onGrab = (u) {
      grabLink.value = u;
      goTab.value = 0;
      showMain();
    };
    // Har download ki apni alag window khulti hai; wo band ho (Settings) to purani chhoti bar
    PcBridge.onDownload = (_) {
      if (!PcDialogs.showProgressBox) _onNewDownload();
    };
    Timer.periodic(const Duration(seconds: 1), (_) => Downloads.I.balance());
    // IDM jaisa: mukammal hone par "Download complete" window
    Downloads.onDone = (it) => PcDialogs.onDone(it);

    // yt-dlp tayyar + naya version (chupke se)
    unawaited(DesktopYtDlp.binDir().then((_) => DesktopYtDlp.selfUpdate()).catchError((_) {}));
    return true;
  }

  static bool get autostart => Settings.prefs.getBool('pc_autostart') ?? true;
  static Future<void> setAutostart(bool v) async {
    await Settings.prefs.setBool('pc_autostart', v);
    try {
      v ? await launchAtStartup.enable() : await launchAtStartup.disable();
    } catch (_) {}
  }

  Future<void> showMain() async {
    if (mini.value) {
      mini.value = false;
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setSize(_normal);
      await windowManager.center();
    }
    // IDM jaisa: screen ke hisab se munasib size, beech mein (na chhoti, na poori screen)
    try {
      final sz = await windowManager.getSize();
      if (!_shownOnce || sz.width < 800 || sz.height < 520) {
        if (await windowManager.isMaximized()) await windowManager.unmaximize();
        await windowManager.setSize(await _goodSize());
        await windowManager.center();
      }
    } catch (_) {}
    _shownOnce = true;
    await windowManager.show();
    await windowManager.focus();
    _visible = true;
  }

  /// Screen ka ~70% chorai, ~78% unchai (1100x720 se zyada nahi)
  Future<Size> _goodSize() async {
    try {
      final d = await screenRetriever.getPrimaryDisplay();
      final v = d.visibleSize ?? d.size;
      return Size(min(1100, v.width * 0.70), min(720, v.height * 0.78));
    } catch (_) {
      return const Size(1000, 660);
    }
  }

  Future<void> hideAll() async {
    await windowManager.hide();
    _visible = false;
  }

  Timer? _doneTimer;

  /// Extension se download aaya
  Future<void> _onNewDownload() async {
    final focused = _visible && !mini.value && await windowManager.isFocused();
    if (focused) {
      goTab.value = 2; // seedha Downloads
      return;
    }
    await showMini();
  }

  Future<void> showMini() async {
    _doneTimer?.cancel();
    mini.value = true;
    await windowManager.setAlwaysOnTop(true);
    await fitMini();
    await windowManager.setAlignment(Alignment.bottomRight);
    await windowManager.show(inactive: true);
    _visible = true;
  }

  /// Bar ki unchai: har download ki ek patti
  Future<void> fitMini() async {
    if (!mini.value) return;
    final n = Downloads.I.items.where((d) => d.active).length.clamp(1, 5);
    await windowManager.setSize(Size(400, 58.0 + n * 74));
  }

  /// Sab mukammal -> thori der baad chhup jao
  void allDone() {
    _doneTimer?.cancel();
    _doneTimer = Timer(const Duration(seconds: 12), () {
      if (mini.value && Downloads.I.activeCount == 0) hideAll();
    });
  }

  @override
  void onWindowClose() => hideAll(); // X = tray mein chhup jao, downloads chalte rahen

  @override
  void onTrayIconMouseDown() => showMain();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem item) {
    switch (item.key) {
      case 'open':
        showMain();
      case 'dl':
        goTab.value = 2;
        showMain();
      case 'exit':
        Tor.I.stop();
        trayManager.destroy();
        windowManager.setPreventClose(false).then((_) => windowManager.destroy()).then((_) => exit(0));
    }
  }
}

/// IDM jaisi chhoti download bar (kone mein, sab se upar)
class MiniBar extends StatefulWidget {
  const MiniBar({super.key});
  @override
  State<MiniBar> createState() => _MiniBarState();
}

class _MiniBarState extends State<MiniBar> {
  int _lastN = -1;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: NX.bg,
      child: AnimatedBuilder(
        animation: Downloads.I,
        builder: (context, _) {
          final active = Downloads.I.items.where((d) => d.active).toList();
          final recent = Downloads.I.items.where((d) => !d.active).take(active.isEmpty ? 1 : 0).toList();
          final show = [...active, ...recent].take(5).toList();
          if (active.length != _lastN) {
            _lastN = active.length;
            WidgetsBinding.instance.addPostFrameCallback((_) => PcShell.I.fitMini());
            if (active.isEmpty) PcShell.I.allDone();
          }
          return Column(
            children: [
              DragToMoveArea(
                child: Container(
                  height: 40,
                  color: NX.card,
                  padding: const EdgeInsets.only(left: 12),
                  child: Row(
                    children: [
                      Icon(Icons.download_rounded, color: NX.cyan, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(active.isEmpty ? 'NexGrab - download mukammal ✓' : 'NexGrab - ${active.length} download chal rahe',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      IconButton(
                        tooltip: 'App kholo',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          PcShell.I.goTab.value = 2;
                          PcShell.I.showMain();
                        },
                        icon: const Icon(Icons.open_in_full_rounded, size: 17),
                      ),
                      IconButton(
                        tooltip: 'Chhupao (download chalta rahega)',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => PcShell.I.hideAll(),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                  children: [for (final d in show) _row(d)],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _row(DownloadItem d) {
    final p = d.progress;
    final txt = switch (d.status) {
      DlStatus.done => '✓ Mukammal  •  ${fmtBytes(d.total)}',
      DlStatus.failed => 'Fail: ${d.error}',
      DlStatus.queued => 'Line mein...',
      _ => d.stage == 'convert'
          ? 'MP4 bana raha hai...'
          : [
              if (p != null) '${(p * 100).toStringAsFixed(0)}%',
              if (d.total > 0) '${fmtBytes(d.received)} / ${fmtBytes(d.total)}',
              if (d.speed > 0) '${fmtBytes(d.speed)}/s',
              if (d.parts > 1) '⚡${d.parts}',
            ].join('  •  '),
    };
    return Container(
      height: 66,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
      decoration: BoxDecoration(color: NX.card2, borderRadius: BorderRadius.circular(9)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(d.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: d.status == DlStatus.done ? 1 : p,
                    minHeight: 5,
                    color: d.status == DlStatus.failed ? NX.red : (d.status == DlStatus.done ? NX.green : NX.cyan),
                    backgroundColor: NX.card,
                  ),
                ),
                Text(txt,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: d.status == DlStatus.failed ? NX.red : NX.muted)),
              ],
            ),
          ),
          if (d.status == DlStatus.done)
            IconButton(
              tooltip: 'Kholo',
              visualDensity: VisualDensity.compact,
              onPressed: () => OpenFilex.open(d.path),
              icon: Icon(Icons.play_circle_rounded, color: NX.green),
            )
          else if (d.active)
            IconButton(
              tooltip: 'Cancel',
              visualDensity: VisualDensity.compact,
              onPressed: () => Downloads.I.cancel(d),
              icon: Icon(Icons.close_rounded, size: 18, color: NX.muted),
            ),
        ],
      ),
    );
  }
}

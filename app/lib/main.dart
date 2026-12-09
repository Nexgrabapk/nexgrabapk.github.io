import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'desktop/pc_shell.dart';
import 'screens/browser_screen.dart';
import 'screens/downloads_screen.dart';
import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'config.dart';
import 'services/bg.dart';
import 'services/downloads.dart';
import 'services/settings.dart';
import 'services/updater.dart';
import 'services/ytdlp.dart';
import 'theme.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await Settings.init();
  if (Platform.isWindows && !await PcShell.I.init(args)) {
    exit(0); // NexGrab pehle se chal rahi thi - usi ki window khul gayi
  }
  await Downloads.I.load();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: NX.bg,
  ));
  runApp(const NexGrabApp());
}

class NexGrabApp extends StatelessWidget {
  const NexGrabApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NexGrab',
      debugShowCheckedModeBanner: false,
      theme: NX.theme(),
      home: Platform.isWindows
          ? ValueListenableBuilder<bool>(
              valueListenable: PcShell.I.mini,
              builder: (c, mini, _) => mini ? const MiniBar() : const Shell(),
            )
          : const Shell(),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  static const _share = MethodChannel('nexgrab/share');
  final _homeKey = GlobalKey<HomeScreenState>();
  final _browserKey = GlobalKey<BrowserScreenState>();
  int _tab = 0;

  void _pcTab() {
    final t = PcShell.I.goTab.value;
    if (t >= 0 && mounted) setState(() => _tab = t);
    PcShell.I.goTab.value = -1;
  }

  void _pcGrab() {
    final u = PcShell.I.grabLink.value;
    if (u.isEmpty) return;
    PcShell.I.grabLink.value = '';
    _openShared(u);
  }

  @override
  void dispose() {
    if (Platform.isWindows) {
      PcShell.I.goTab.removeListener(_pcTab);
      PcShell.I.grabLink.removeListener(_pcGrab);
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) {
      PcShell.I.goTab.addListener(_pcTab);
      PcShell.I.grabLink.addListener(_pcGrab);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _pcTab();
        _pcGrab();
      });
    }
    _share.setMethodCallHandler((call) async {
      if (call.method == 'shared' && call.arguments is String) _openShared(call.arguments as String);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final s = await _share.invokeMethod<String>('getShared');
        if (s != null && s.isNotEmpty) _openShared(s);
      } catch (_) {}
      await _showCrash();
      if (Platform.isAndroid) await Bg.sysCleanup(AppConfig.appVersion);
      // Purani app jaisa: app khulte hi yt-dlp tayyar + (2 din baad) background mein naya version
      if (Platform.isAndroid) YtDlp.version();
      if (mounted) Updater.check(context, silent: true);
    });
  }

  /// Pichli dafa app crash hui ho to error dikhao (copy kar ke bhej sakein).
  Future<void> _showCrash() async {
    String? log;
    try {
      log = await const MethodChannel('nexgrab/crash').invokeMethod<String>('take');
    } catch (_) {}
    if (log == null || log.isEmpty || !mounted) return;
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: NX.card,
        title: const Text('Pichli dafa masla aaya tha'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Yeh error copy kar ke developer ko bhej dein:', style: TextStyle(fontSize: 13)),
                const SizedBox(height: 6),
                SelectableText(log!, style: const TextStyle(fontSize: 11, color: NX.muted)),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: log!)),
            child: const Text('Copy'),
          ),
          FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Theek hai')),
        ],
      ),
    );
  }

  void _openShared(String text) {
    setState(() => _tab = 0);
    WidgetsBinding.instance.addPostFrameCallback((_) => _homeKey.currentState?.setLink(text));
  }

  @override
  Widget build(BuildContext context) {
    const titles = ['NexGrab', 'Browser', 'Downloads', 'Settings'];
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_tab == 1 && await (_browserKey.currentState?.goBack() ?? Future.value(false))) return;
        setState(() => _tab = 0);
      },
      child: Scaffold(
      appBar: (_tab == 0 || _tab == 1)
          ? null
          : AppBar(title: Text(titles[_tab]), toolbarHeight: 50),
      body: SafeArea(
        child: IndexedStack(
          index: _tab,
          children: [
            HomeScreen(key: _homeKey, onStarted: () => setState(() => _tab = 2)),
            if (Platform.isWindows) const _PcBrowserInfo() else BrowserScreen(key: _browserKey, onGrab: _openShared),
            const DownloadsScreen(),
            const SettingsScreen(),
          ],
        ),
      ),
      bottomNavigationBar: AnimatedBuilder(
        animation: Downloads.I,
        builder: (context, _) {
          final n = Downloads.I.activeCount;
          return NavigationBar(
            height: 62,
            backgroundColor: NX.card,
            indicatorColor: NX.cyan.withValues(alpha: 0.18),
            selectedIndex: _tab,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: [
              const NavigationDestination(icon: Icon(Icons.bolt_rounded), label: 'Grab'),
              const NavigationDestination(icon: Icon(Icons.travel_explore_rounded), label: 'Browser'),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: n > 0,
                  label: Text('$n'),
                  child: const Icon(Icons.download_rounded),
                ),
                label: 'Downloads',
              ),
              const NavigationDestination(icon: Icon(Icons.settings_rounded), label: 'Settings'),
            ],
          );
        },
      ),
      ),
    );
  }
}

/// PC par: apna Chrome/Edge + NexGrab extension (IDM jaisa)
class _PcBrowserInfo extends StatelessWidget {
  const _PcBrowserInfo();
  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.extension_rounded, size: 44, color: NX.cyan),
            SizedBox(height: 10),
            Text('PC par apna Chrome / Edge hi browser hai', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            SizedBox(height: 6),
            Text(
              'NexGrab extension lagayein (Settings → Browser extension). Phir kisi bhi site par video ke upar '
              '"⬇ Download" button aayega: resolution chunein, download yahan NexGrab mein shuru.',
              textAlign: TextAlign.center,
              style: TextStyle(color: NX.muted, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

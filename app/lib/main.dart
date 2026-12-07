import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/browser_screen.dart';
import 'screens/downloads_screen.dart';
import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'services/downloads.dart';
import 'services/settings.dart';
import 'services/updater.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Settings.init();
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
      home: const Shell(),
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

  @override
  void initState() {
    super.initState();
    _share.setMethodCallHandler((call) async {
      if (call.method == 'shared' && call.arguments is String) _openShared(call.arguments as String);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final s = await _share.invokeMethod<String>('getShared');
        if (s != null && s.isNotEmpty) _openShared(s);
      } catch (_) {}
      await _showCrash();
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
            BrowserScreen(key: _browserKey, onGrab: _openShared),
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

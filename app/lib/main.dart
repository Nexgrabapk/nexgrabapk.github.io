import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
      if (mounted) Updater.check(context, silent: true);
    });
  }

  void _openShared(String text) {
    setState(() => _tab = 0);
    WidgetsBinding.instance.addPostFrameCallback((_) => _homeKey.currentState?.setLink(text));
  }

  @override
  Widget build(BuildContext context) {
    const titles = ['NexGrab', 'Downloads', 'Settings'];
    return Scaffold(
      appBar: _tab == 0
          ? null
          : AppBar(title: Text(titles[_tab]), toolbarHeight: 50),
      body: SafeArea(
        child: IndexedStack(
          index: _tab,
          children: [
            HomeScreen(key: _homeKey, onStarted: () => setState(() => _tab = 1)),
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
    );
  }
}

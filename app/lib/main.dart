import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'desktop/pc_shell.dart';
import 'desktop/pc_win_app.dart';
import 'screens/browser_screen.dart';
import 'screens/downloads_screen.dart';
import 'screens/home_screen.dart';
import 'screens/open_file.dart';
import 'screens/settings_screen.dart';
import 'config.dart';
import 'services/archive_files.dart';
import 'services/batch.dart';
import 'services/bg.dart';
import 'desktop/pc_dialogs.dart';
import 'services/tor.dart';
import 'services/downloads.dart';
import 'services/settings.dart';
import 'services/updater.dart';
import 'services/ytdlp.dart';
import 'theme.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // PC ki chhoti alag window (IDM jaisi): main app ne kholi hai
  final win = Platform.isWindows ? Platform.environment['NXWIN'] : null;
  if (win != null && win.isNotEmpty) return runPcWindow(win);
  await Settings.init();
  if (Platform.isWindows && !await PcShell.I.init(args)) {
    exit(0); // NexGrab pehle se chal rahi thi - usi ki window khul gayi
  }
  await Downloads.I.load();
  NX.mode.value = Settings.prefs.getString('theme') ?? 'system';
  runApp(const NexGrabApp());
}

/// Light / dark: Settings ka chunaav, ya "System" par phone / Windows ki setting
class NexGrabApp extends StatefulWidget {
  const NexGrabApp({super.key});

  @override
  State<NexGrabApp> createState() => _NexGrabAppState();
}

class _NexGrabAppState extends State<NexGrabApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NX.mode.addListener(_re);
  }

  @override
  void dispose() {
    NX.mode.removeListener(_re);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    if (NX.mode.value == 'system') _re();
  }

  void _re() {
    if (mounted) setState(() {});
  }

  bool _isDark() {
    final m = NX.mode.value;
    if (m == 'light') return false;
    if (m == 'dark') return true;
    return WidgetsBinding.instance.platformDispatcher.platformBrightness != Brightness.light;
  }

  @override
  Widget build(BuildContext context) {
    NX.dark = _isDark();
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: NX.dark ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: NX.bg,
      systemNavigationBarIconBrightness: NX.dark ? Brightness.light : Brightness.dark,
    ));
    return MaterialApp(
      // Theme badle to poori app naye rangon se dobara bane
      key: ValueKey(NX.dark),
      title: 'NexGrab',
      debugShowCheckedModeBanner: false,
      navigatorKey: PcDialogs.navKey,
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
    // Phone: APK / PDF / ZIP waghera utar gayi to wahin se Install / Kholo (video-gaane Downloads mein, jaisa pehle)
    if (Platform.isAndroid) {
      Timer.periodic(const Duration(seconds: 1), (_) => Downloads.I.balance());
      Downloads.onDone = (it) {
        if (!mounted || !Bg.front || it.path.isEmpty || isMedia(it.path) || Batch.started.contains(it.id)) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            persist: false,
            duration: const Duration(seconds: 8),
            content: Text('${it.title} aa gayi', maxLines: 1, overflow: TextOverflow.ellipsis),
            action: SnackBarAction(textColor: NX.cyan, label: openLabel(it.path), onPressed: () => openFile(context, it.path, it.title)),
          ));
      };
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
      // X ka purana (ban hua) login app ke browser se hata do - app ab X par kabhi account istemal nahi karti
      if (Platform.isAndroid && Settings.prefs.getBool('xCookiesCleared') != true) {
        await Bg.clearCookies('https://x.com/');
        await Bg.clearCookies('https://twitter.com/');
        await Settings.prefs.setBool('xCookiesCleared', true);
      }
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
                SelectableText(log!, style: TextStyle(fontSize: 11, color: NX.muted)),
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

  /// PC: left side menu (Grab / Downloads / Settings) + Tor switch + Extension - Browser nahi (apna Chrome)
  Widget _pcLayout() {
    const map = {0: 0, 2: 1, 3: 2};
    const back = [0, 2, 3];
    return Scaffold(
      body: Row(children: [
        AnimatedBuilder(
          animation: Listenable.merge([Downloads.I, Tor.I]),
          builder: (context, _) {
            final n = Downloads.I.activeCount;
            return NavigationRail(
              extended: true,
              minExtendedWidth: 210,
              backgroundColor: NX.card,
              indicatorColor: NX.cyan.withValues(alpha: 0.18),
              selectedIndex: map[_tab] ?? 0,
              onDestinationSelected: (i) => setState(() => _tab = back[i]),
              leading: Padding(
                padding: const EdgeInsets.fromLTRB(8, 18, 8, 18),
                child: ShaderMask(
                  shaderCallback: (r) => NX.gradient.createShader(r),
                  child: const Text('NexGrab', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
                ),
              ),
              destinations: [
                const NavigationRailDestination(icon: Icon(Icons.bolt_rounded), label: Text('Grab (link)')),
                NavigationRailDestination(
                  icon: Badge(isLabelVisible: n > 0, label: Text('$n'), child: const Icon(Icons.download_rounded)),
                  label: const Text('Downloads'),
                ),
                const NavigationRailDestination(icon: Icon(Icons.settings_rounded), label: Text('Settings')),
              ],
              trailing: Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
                    child: SizedBox(
                      width: 186,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                          decoration: BoxDecoration(color: NX.card2, borderRadius: BorderRadius.circular(10)),
                          child: Row(children: [
                            Icon(Icons.security_rounded, size: 18, color: Tor.I.isOn ? NX.green : NX.muted),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                Tor.I.isOn ? 'Tor ON' : (Tor.I.isStarting ? 'Tor ${Tor.I.progress}%' : 'Tor OFF'),
                                style: TextStyle(fontSize: 13, color: Tor.I.isOn ? NX.green : null),
                              ),
                            ),
                            Switch(
                              value: Tor.I.isOn || Tor.I.isStarting,
                              onChanged: (v) => v ? Tor.I.start() : Tor.I.stop(),
                            ),
                          ]),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          Tor.I.isOn ? 'Har link Tor se download hoga' : 'Band sites ke liye Tor on karein',
                          style: TextStyle(fontSize: 11, color: NX.muted),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () => PcDialogs.extension(context),
                            icon: const Icon(Icons.extension_rounded, size: 18),
                            label: const Text('Browser Extension'),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        Expanded(
          child: Column(children: [
            if (_tab != 0)
              Container(
                height: 56,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(_tab == 2 ? 'Downloads' : 'Settings', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              ),
            Expanded(
              child: IndexedStack(
                index: _tab,
                children: [
                  HomeScreen(key: _homeKey, onStarted: () => setState(() => _tab = 2)),
                  const SizedBox.shrink(),
                  const DownloadsScreen(),
                  const SettingsScreen(),
                ],
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (Platform.isWindows) return _pcLayout();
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

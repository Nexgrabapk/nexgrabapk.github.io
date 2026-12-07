import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';

import '../config.dart';
import '../services/api.dart';
import '../services/downloads.dart';
import '../services/extension_export.dart';
import '../services/settings.dart';
import '../services/tor.dart';
import '../services/updater.dart';
import '../theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _server = TextEditingController(text: Settings.server);
  String _dir = '...';
  String _quality = Settings.defaultQuality;
  bool _testing = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    Downloads.saveDir().then((d) {
      if (mounted) setState(() => _dir = d.path);
    });
  }

  @override
  void dispose() {
    _server.dispose();
    super.dispose();
  }

  Future<void> _saveServer() async {
    await Settings.setServer(_server.text);
    _server.text = Settings.server;
    await _test();
  }

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _status = '';
    });
    final ok = await Api.ping();
    if (!mounted) return;
    setState(() {
      _testing = false;
      _status = ok ? 'Server online ✓' : 'Server se rabta nahi hua (HF Space so raha ho to 1 minute baad dobara try karein)';
    });
  }

  @override
  Widget build(BuildContext context) {
    const qualities = {
      'best': 'Best',
      '1080': '1080p',
      '720': '720p',
      '480': '480p',
      '360': '360p',
      'audio': 'MP3',
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
      children: [
        _title('Download server'),
        NxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _server,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.dns_rounded, color: NX.cyan)),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: NxButton(label: 'Save & test', icon: Icons.check_rounded, busy: _testing, onTap: _saveServer),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      _server.text = AppConfig.defaultServer;
                      _saveServer();
                    },
                    child: const Text('Default'),
                  ),
                ],
              ),
              if (_status.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(_status,
                    style: TextStyle(fontSize: 12, color: _status.contains('✓') ? NX.green : NX.red)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        _title('Default quality'),
        NxCard(
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: qualities.entries.map((e) {
              final sel = e.key == _quality;
              return ChoiceChip(
                label: Text(e.value),
                selected: sel,
                visualDensity: VisualDensity.compact,
                selectedColor: NX.cyan.withValues(alpha: 0.22),
                side: BorderSide(color: sel ? NX.cyan : Colors.white12),
                onSelected: (_) {
                  Settings.setDefaultQuality(e.key);
                  setState(() => _quality = e.key);
                },
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 10),
        _title('Downloads (IDM jaisa)'),
        NxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Ek saath kitne downloads: ${Settings.maxParallel}', style: const TextStyle(fontSize: 13)),
              Slider(
                value: Settings.maxParallel.toDouble(),
                min: 1,
                max: 5,
                divisions: 4,
                label: '${Settings.maxParallel}',
                onChanged: (v) {
                  Settings.setMaxParallel(v.round());
                  setState(() {});
                },
              ),
              Text('Ek file kitne hisson mein (speed): ${Settings.connections}', style: const TextStyle(fontSize: 13)),
              Slider(
                value: Settings.connections.toDouble(),
                min: 1,
                max: 8,
                divisions: 7,
                label: '${Settings.connections}',
                onChanged: (v) {
                  Settings.setConnections(v.round());
                  setState(() {});
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Video hamesha H.264 MP4 (har jagah chale)'),
                subtitle: const Text('VP9 / AV1 / WebM ho to phone par khud convert'),
                value: Settings.h264,
                onChanged: (v) {
                  Settings.setH264(v);
                  setState(() {});
                },
              ),
              const Text('Download chalte waqt app background mein bhi chalti rehti hai (notification).',
                  style: TextStyle(color: NX.muted, fontSize: 12)),
            ],
          ),
        ),
        if (Tor.I.supported) ...[
          const SizedBox(height: 10),
          _title('🧅 Tor (app ke andar, Orbot nahi chahiye)'),
          NxCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: AnimatedBuilder(
              animation: Tor.I,
              builder: (context, _) => Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Tor chalu'),
                    subtitle: Text(switch (Tor.I.state) {
                      'on' => 'Connected ✓',
                      'starting' => 'Connect ho raha hai... ${Tor.I.progress}%',
                      'error' => 'Connect nahi hua, dobara try karein',
                      _ => 'Band',
                    }),
                    value: Tor.I.isOn || Tor.I.isStarting,
                    onChanged: (v) => v ? Tor.I.start() : Tor.I.stop(),
                  ),
                  if (Tor.I.isOn)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () async {
                          final msg = await Tor.I.test();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                          }
                        },
                        icon: const Icon(Icons.verified_user_rounded, size: 18),
                        label: Text(Tor.I.webProxy ? 'Tor test karo  •  Browser: Tor se ✓' : 'Tor test karo  •  Browser: normal'),
                      ),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Direct downloads bhi Tor se'),
                    subtitle: const Text('.onion links hamesha Tor se jaate hain'),
                    value: Settings.torDownloads,
                    onChanged: (v) {
                      Settings.setTorDownloads(v);
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        _title('Files kahan save hoti hain'),
        NxCard(
          child: Row(
            children: [
              const Icon(Icons.folder_rounded, color: NX.violet),
              const SizedBox(width: 10),
              Expanded(child: Text(_dir, style: const TextStyle(fontSize: 12.5))),
            ],
          ),
        ),
        if (!Platform.isAndroid && !Platform.isIOS) ...[
          const SizedBox(height: 10),
          _title('Browser Extension (Chrome / Edge)'),
          NxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'YouTube, Instagram, TikTok par "⬇ NexGrab" button. Extension ki files aap ke PC par aa jayengi, phir 4 steps mein browser mein add ho jati hai.',
                  style: TextStyle(color: NX.muted, fontSize: 12.5),
                ),
                const SizedBox(height: 8),
                NxButton(
                  label: 'Downloads folder mein rakho',
                  icon: Icons.extension_rounded,
                  onTap: () => _exportExt(false),
                ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(40),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => _exportExt(true),
                  icon: const Icon(Icons.folder_open_rounded, size: 18),
                  label: const Text('Jagah khud chuno'),
                ),
                TextButton(onPressed: () => _guide(null), child: const Text('Guide dekho')),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        _title('App'),
        NxCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Icon(Icons.system_update_rounded, color: NX.cyan),
                title: const Text('Update check karo'),
                subtitle: Text('Current version ${AppConfig.appVersion}'),
                onTap: () => Updater.check(context),
              ),
              const Divider(height: 1, color: Colors.white10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.asset('assets/logo.png', width: 26, height: 26),
                ),
                title: const Text('${AppConfig.appName} v${AppConfig.appVersion}'),
                subtitle: const Text('Developer: ${AppConfig.developer}'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _exportExt(bool ask) async {
    try {
      final path = await ExtensionExport.export(askFolder: ask);
      if (path == null || !mounted) return;
      _guide(path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Extension save nahi hui: $e')));
      }
    }
  }

  void _guide(String? path) {
    const steps = [
      'Chrome mein address bar par likho: chrome://extensions  (Edge: edge://extensions)',
      'Upar right side "Developer mode" ON karo.',
      '"Load unpacked" dabao.',
      'NexGrab-Extension folder chuno (jis mein manifest.json hai) aur Select Folder.',
      'Ho gaya! Video page par neeche "⬇ NexGrab" button aayega. Link par right-click bhi kaam karta hai.',
    ];
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: NX.card,
        title: Text(path == null ? 'Extension kaise add karein' : 'Extension save ho gayi ✓'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (path != null) ...[
                const Text('Folder:', style: TextStyle(color: NX.muted, fontSize: 12)),
                SelectableText(path, style: const TextStyle(fontSize: 12.5)),
                const SizedBox(height: 10),
              ],
              for (var i = 0; i < steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('${i + 1}. ${steps[i]}', style: const TextStyle(fontSize: 13)),
                ),
              const Text('Note: yeh folder delete na karna, warna extension band ho jayegi.',
                  style: TextStyle(color: NX.muted, fontSize: 12)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(const ClipboardData(text: 'chrome://extensions')),
            child: const Text('chrome://extensions copy'),
          ),
          if (path != null)
            TextButton(onPressed: () => OpenFilex.open(path), child: const Text('Folder kholo')),
          FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Theek hai')),
        ],
      ),
    );
  }

  Widget _title(String t) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 5),
        child: Text(t, style: const TextStyle(color: NX.muted, fontSize: 12.5, fontWeight: FontWeight.w600)),
      );
}

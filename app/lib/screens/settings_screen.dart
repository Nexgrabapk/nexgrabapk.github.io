import 'package:flutter/material.dart';

import '../config.dart';
import '../services/api.dart';
import '../services/downloads.dart';
import '../services/settings.dart';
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

  Widget _title(String t) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 5),
        child: Text(t, style: const TextStyle(color: NX.muted, fontSize: 12.5, fontWeight: FontWeight.w600)),
      );
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';

import '../config.dart';
import '../services/bg.dart';
import '../services/downloads.dart';
import '../services/extension_export.dart';
import '../services/settings.dart';
import '../services/tor.dart';
import '../services/updater.dart';
import '../services/ytdlp.dart';
import '../theme.dart';
import '../widgets_leftover.dart';
import '../desktop/pc_dialogs.dart';
import '../desktop/pc_shell.dart';
import 'accounts.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _phone = Bg.state();
  String _dir = '...';
  String _quality = Settings.defaultQuality;

  @override
  void initState() {
    super.initState();
    Downloads.saveDir().then((d) {
      if (mounted) setState(() => _dir = d.path);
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
                side: BorderSide(color: sel ? NX.cyan : NX.line),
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
                  Downloads.I.refill();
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
              if (Platform.isAndroid)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Speed balancer'),
                  subtitle: const Text('Kai files ek saath hon to speed sab mein barabar'),
                  value: Settings.balancer,
                  onChanged: (v) async {
                    await Settings.setBalancer(v);
                    setState(() {});
                  },
                ),
              const LeftoverBar(),
              FutureBuilder<(String, List<String>)>(
                future: _phone,
                builder: (_, s) {
                  final (phone, bad) = s.data ?? ('', const <String>[]);
                  return Text(
                      'Download chalte waqt app background mein bhi chalti rehti hai (notification).'
                      '${phone.isEmpty ? '' : '\n$phone\n${bad.isEmpty ? 'Phone ki koi pabandi nahi' : 'Peeche speed girane wali cheezein: ${bad.join(', ')}'}'}',
                      style: TextStyle(color: bad.isEmpty ? NX.muted : NX.red, fontSize: 12));
                },
              ),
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
                      'starting' => 'Connect ho raha hai... ${Tor.I.progress}%'
                          '${Tor.I.mode == 'direct' ? '' : ' (${Tor.I.mode[0].toUpperCase()}${Tor.I.mode.substring(1)} bridge)'}',
                      'error' => 'Connect nahi hua (is network par Tor band hai). WiFi par try karein.',
                      _ => 'Band',
                    }
                        + (Tor.I.log.isNotEmpty && !Tor.I.isOn ? '\n${Tor.I.log}' : '')
                        + (Tor.I.isStarting && Tor.I.mode != 'direct' ? '\nBridge par 2-4 minute lag sakte hain' : '')),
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
                  Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Tor on ho to Browser aur saari downloads Tor se jati hain. Band sites Tor off ho tab bhi khud Tor se try hoti hain.',
                      style: TextStyle(color: NX.muted, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (Platform.isAndroid) ...[
          const SizedBox(height: 10),
          _title('Accounts (Instagram / Facebook / X / YouTube)'),
          const AccountsCard(),
        ],
        const SizedBox(height: 10),
        _title('Files kahan save hoti hain'),
        NxCard(
          child: Row(
            children: [
              Icon(Icons.folder_rounded, color: NX.violet),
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
                Text(
                  'IDM jaisa: kisi bhi site par chalti video ke upar "⬇ Download" button. Resolution chunein, download yahan NexGrab mein. '
                  'Extension ki files aap ke PC par aa jayengi, phir 4 steps mein browser mein add ho jati hai.',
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
        if (Platform.isWindows) ...[
          const SizedBox(height: 10),
          _title('PC'),
          NxCard(
            child: Column(children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Windows ke saath khud chalu ho'),
                subtitle: const Text('Tray mein chupi rehti hai, extension ke downloads foran pakarti hai (IDM jaisa)'),
                value: PcShell.autostart,
                onChanged: (v) async {
                  await PcShell.setAutostart(v);
                  setState(() {});
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Download se pehle poochho'),
                subtitle: const Text('File ka naam, jagah (folder), category - Start / Later / Cancel'),
                value: PcDialogs.askBefore,
                onChanged: (v) async {
                  await PcDialogs.setAskBefore(v);
                  setState(() {});
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Download ki detail window'),
                subtitle: const Text('Raftaar, baqi waqt, har connection ki patti, Pause / Cancel'),
                value: PcDialogs.showProgressBox,
                onChanged: (v) async {
                  await PcDialogs.setShowProgressBox(v);
                  setState(() {});
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Speed balancer'),
                subtitle: const Text('Kai files ek saath hon to speed sab mein barabar'),
                value: Settings.balancer,
                onChanged: (v) async {
                  await Settings.setBalancer(v);
                  setState(() {});
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('"Download complete" window'),
                subtitle: const Text('Open / Open with / Open folder'),
                value: PcDialogs.showDoneBox,
                onChanged: (v) async {
                  await PcDialogs.setShowDoneBox(v);
                  setState(() {});
                },
              ),
            ]),
          ),
        ],
        const SizedBox(height: 10),
        _title('Theme'),
        NxCard(
          padding: const EdgeInsets.all(10),
          child: ValueListenableBuilder<String>(
            valueListenable: NX.mode,
            builder: (context, m, _) => SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'system', icon: Icon(Icons.brightness_auto_rounded), label: Text('System')),
                  ButtonSegment(value: 'light', icon: Icon(Icons.light_mode_rounded), label: Text('Light')),
                  ButtonSegment(value: 'dark', icon: Icon(Icons.dark_mode_rounded), label: Text('Dark')),
                ],
                selected: {m},
                onSelectionChanged: (v) {
                  Settings.prefs.setString('theme', v.first);
                  NX.mode.value = v.first;
                },
              ),
            ),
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
                leading: Icon(Icons.system_update_rounded, color: NX.cyan),
                title: const Text('Update check karo'),
                subtitle: Text('Current version ${AppConfig.appVersion}'),
                onTap: () => Updater.check(context),
              ),
              if (Platform.isAndroid) ...[
                Divider(height: 1, color: NX.line),
                const _YtDlpTile(),
              ],
              Divider(height: 1, color: NX.line),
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
                Text('Folder:', style: TextStyle(color: NX.muted, fontSize: 12)),
                SelectableText(path, style: const TextStyle(fontSize: 12.5)),
                const SizedBox(height: 10),
              ],
              for (var i = 0; i < steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('${i + 1}. ${steps[i]}', style: const TextStyle(fontSize: 13)),
                ),
              Text('Note: yeh folder delete na karna, warna extension band ho jayegi.',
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
        child: Text(t, style: TextStyle(color: NX.muted, fontSize: 12.5, fontWeight: FontWeight.w600)),
      );
}


/// yt-dlp ka version + abhi update (YouTube waghera badalte rehte hain)
class _YtDlpTile extends StatefulWidget {
  const _YtDlpTile();

  @override
  State<_YtDlpTile> createState() => _YtDlpTileState();
}

class _YtDlpTileState extends State<_YtDlpTile> {
  String _v = '...';
  String _msg = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    YtDlp.version().then((v) {
      if (mounted) setState(() => _v = v ?? '-');
    });
  }

  Future<void> _update() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _msg = 'GitHub se naya yt-dlp la raha hai...';
    });
    final r = await YtDlp.update();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _v = (r['version'] ?? _v).toString();
      _msg = (r['msg'] ?? '').toString();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: _busy
          ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(Icons.memory_rounded, color: NX.cyan),
      title: Text('yt-dlp $_v'),
      subtitle: Text(_msg.isEmpty ? 'Dabayein: abhi naya version check / update karo' : _msg),
      onTap: _update,
    );
  }
}

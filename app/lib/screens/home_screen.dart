import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../desktop/pc_dialogs.dart';
import '../services/api.dart';
import '../services/tor.dart';
import '../services/downloads.dart';
import '../services/settings.dart';
import '../services/batch.dart';
import '../services/ytdlp.dart';
import '../theme.dart';
import 'accounts.dart';
import 'batch_screen.dart';
import '../widgets/nx_thumb.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onStarted;
  const HomeScreen({super.key, required this.onStarted});

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> {
  final _ctrl = TextEditingController();
  bool _loading = false;
  String _error = '';
  VideoInfo? _info;
  String _selected = 'best';

  /// Share se aaya link yahan aata hai.
  void setLink(String text) {
    final url = Api.extractUrl(text) ?? text.trim();
    _ctrl.text = url;
    text.startsWith('list:') ? _playlist() : _fetch();
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = d?.text ?? '';
    if (t.trim().isEmpty) {
      _snack('Clipboard khali hai');
      return;
    }
    setLink(t);
  }

  /// Har nayi talaash ka number: purani ka jawab der se aaye to chhor do (naya link pehle)
  int _gen = 0;

  /// Poori playlist / mix: saare videos list wali screen mein, quality chuno aur sab download
  Future<void> _playlist() async {
    final g = ++_gen;
    final url = Api.extractUrl(_ctrl.text) ?? '';
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = '';
      _info = null;
    });
    Api.status.value = 'Playlist ke videos ki list nikal raha hoon...';
    try {
      final (name, l) = await YtDlp.playlist(url).timeout(const Duration(seconds: 120),
          onTimeout: () => throw Exception('Bahut der lag gayi - net check karein aur dobara try karein'));
      if (g != _gen || !mounted) return;
      Batch.I.load();
      final n = Batch.I.add([for (final v in l) v.$2], names: {for (final v in l) v.$2: v.$1});
      _ctrl.clear();
      _snack(n == l.length ? '$name: $n videos list mein' : '$name: $n naye videos, ${l.length - n} pehle se list mein thay');
      Navigator.push(context, MaterialPageRoute(builder: (_) => BatchScreen(onDownloads: widget.onStarted)));
    } catch (e) {
      if (g == _gen && mounted) setState(() => _error = '$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (g == _gen && mounted) setState(() => _loading = false);
    }
  }

  Future<void> _fetch() async {
    final g = ++_gen;
    final url = Api.extractUrl(_ctrl.text) ?? '';
    if (url.isEmpty) {
      setState(() => _error = 'Sahi link paste karein (https:// se shuru)');
      return;
    }
    if (YtDlp.isListPage(url)) return _playlist();
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = '';
      _info = null;
    });
    try {
      final info = await Api.fetchInfo(url);
      if (g != _gen || !mounted) return; // naya link aa chuka - ye purana jawab hai
      final pref = Settings.defaultQuality;
      setState(() {
        _info = info;
        _selected = info.qualities.any((q) => q.id == pref) ? pref : info.qualities.first.id;
      });
    } catch (e) {
      if (g == _gen && mounted) setState(() => _error = e.toString());
    } finally {
      if (g == _gen && mounted) setState(() => _loading = false);
    }
  }

  void _download() {
    final info = _info;
    if (info == null) return;
    final q = info.qualities.firstWhere((e) => e.id == _selected, orElse: () => info.qualities.first);
    if (Platform.isWindows) {
      PcDialogs.request(info, q); // IDM jaisa: naam / jagah poochh kar
    } else {
      Downloads.I.start(info, q);
      _snack('Download shuru: ${q.label}');
    }
    setState(() {
      _info = null;
      _ctrl.clear();
    });
    widget.onStarted();
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
      children: [
        _hero(),
        const SizedBox(height: 10),
        NxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _ctrl,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _fetch(),
                decoration: InputDecoration(
                  hintText: 'Video ka link yahan paste karein',
                  prefixIcon: Icon(Icons.link_rounded, color: NX.cyan),
                  suffixIcon: _ctrl.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () => setState(() {
                            _gen++; // chalti talaash chhor do
                            _loading = false;
                            _ctrl.clear();
                            _info = null;
                            _error = '';
                          }),
                        ),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        side: BorderSide(color: NX.cyan.withValues(alpha: 0.5)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _paste, // talaash chal rahi ho tab bhi naya link de sakte hain
                      icon: const Icon(Icons.content_paste_rounded, size: 18),
                      label: const Text('Paste'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: NxButton(
                      label: 'Grab',
                      icon: Icons.bolt_rounded,
                      onTap: _fetch, // dobara dabane par nayi talaash (purani chhor di jati hai)
                    ),
                  ),
                ],
              ),
              if (YtDlp.hasList(Api.extractUrl(_ctrl.text) ?? '')) ...[
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(42),
                    side: BorderSide(color: NX.violet.withValues(alpha: 0.6)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _playlist,
                  icon: const Icon(Icons.playlist_play_rounded, size: 20),
                  label: Text(YtDlp.isMix(Api.extractUrl(_ctrl.text)!) ? 'Poora mix (50 videos tak)' : 'Poori playlist (sab videos)'),
                ),
              ],
              const SizedBox(height: 4),
              TextButton.icon(
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BatchScreen(onDownloads: widget.onStarted))),
                icon: const Icon(Icons.table_rows_rounded, size: 18),
                label: const Text('Zyada links ek saath (Excel / list)'),
              ),
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_error, style: TextStyle(color: NX.red, fontSize: 13)),
                if (Platform.isAndroid && Accounts.forUrl(_ctrl.text) != null && _error.toLowerCase().contains('login') && !_error.contains('connected hai'))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () async {
                        final a = Accounts.forUrl(_ctrl.text)!;
                        if (await Accounts.connect(context, a)) _fetch();
                      },
                      icon: const Icon(Icons.login_rounded, size: 18),
                      label: Text('Private video? ${Accounts.forUrl(_ctrl.text)!.name} account (zaroori nahi)'),
                    ),
                  ),
                // Doosri site ne khud login / private kaha: sirf usi site ka login (zaroorat par)
                if (Platform.isAndroid && Accounts.otherFor(_ctrl.text) != null && _error.toLowerCase().contains('login'))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () async {
                        if (await Accounts.connect(context, Accounts.otherFor(_ctrl.text)!)) _fetch();
                      },
                      icon: const Icon(Icons.key_rounded, size: 18),
                      label: Text('${Accounts.otherFor(_ctrl.text)!.name} par login karein (sirf is site ke liye)'),
                    ),
                  ),
                if (Api.extractUrl(_ctrl.text) != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () => setState(() {
                        _error = '';
                        _info = Api.directInfo(Api.extractUrl(_ctrl.text)!);
                        _selected = 'original';
                      }),
                      icon: const Icon(Icons.file_download_outlined, size: 18),
                      label: const Text('Seedha file download karo'),
                    ),
                  ),
              ],
            ],
          ),
        ),
        if (_loading) ...[
          const SizedBox(height: 10),
          NxCard(
            child: Row(
              children: [
                SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 10),
                Expanded(
                  // Abhi kya ho raha hai (Tor chal raha ho to us ka % bhi)
                  child: AnimatedBuilder(
                    animation: Listenable.merge([Api.status, Tor.I]),
                    builder: (context, _) {
                      var t = Api.status.value.isEmpty ? 'Video ki details nikal raha hoon...' : Api.status.value;
                      if (Tor.I.isStarting && t.contains('Tor')) t = '$t ${Tor.I.progress}%';
                      return Text(t, style: TextStyle(color: NX.muted));
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_info != null) ...[
          const SizedBox(height: 10),
          _infoCard(_info!),
        ],
        const SizedBox(height: 12),
        _sites(),
      ],
    );
  }

  Widget _hero() {
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.asset('assets/logo.png', width: 40, height: 40),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ShaderMask(
                shaderCallback: (r) => NX.gradient.createShader(r),
                child: const Text('NexGrab',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Colors.white, height: 1.1)),
              ),
              Text('Link paste karo, video grab karo',
                  style: TextStyle(color: NX.muted, fontSize: 12.5)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _infoCard(VideoInfo info) {
    return NxCard(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 110,
                  height: 66,
                  child: info.thumbnail.isEmpty
                      ? _thumbPlaceholder(info.direct)
                      : NxThumb(info.thumbnail),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(info.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, height: 1.25)),
                    const SizedBox(height: 4),
                    Text(
                      [info.platform, info.uploader, info.duration].where((e) => e.isNotEmpty).join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: NX.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text('Quality', style: TextStyle(color: NX.muted, fontSize: 12)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: info.qualities.map((q) {
              final sel = q.id == _selected;
              return ChoiceChip(
                label: Text(q.size == null || q.size!.isEmpty ? q.label : '${q.label} • ${q.size}'),
                selected: sel,
                visualDensity: VisualDensity.compact,
                selectedColor: NX.cyan.withValues(alpha: 0.22),
                side: BorderSide(color: sel ? NX.cyan : NX.line),
                onSelected: (_) => setState(() => _selected = q.id),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          NxButton(label: 'Download', icon: Icons.download_rounded, onTap: _download),
        ],
      ),
    );
  }

  Widget _thumbPlaceholder(bool direct) => Container(
        color: NX.card2,
        child: Icon(direct ? Icons.insert_drive_file_rounded : Icons.play_circle_fill_rounded,
            color: NX.cyan, size: 30),
      );

  Widget _sites() {
    const sites = ['YouTube', 'Instagram', 'Facebook', 'TikTok', 'X', 'Pinterest', 'Snapchat', 'Reddit', 'Vimeo', 'Koi bhi file link'];
    return NxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Supported', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: sites
                .map((s) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: NX.card2,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(s, style: TextStyle(fontSize: 12, color: NX.muted)),
                    ))
                .toList(),
          ),
          const SizedBox(height: 8),
          Text(
            'Tip: YouTube/Instagram mein Share → NexGrab chunein, link khud aa jayega. Download ke baad Share button se WhatsApp par bhejein.',
            style: TextStyle(color: NX.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

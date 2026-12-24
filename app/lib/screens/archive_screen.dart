import 'dart:io';

import 'package:flutter/material.dart';

import '../services/archive_files.dart';
import '../services/bg.dart';
import '../services/downloads.dart';
import '../theme.dart';
import 'open_file.dart';
import 'player_screen.dart';

/// ZIP / RAR ke andar: videos sab se upar, dabao aur chalao. "Bahar nikalo" se NexGrab folder mein.
class ArchiveScreen extends StatefulWidget {
  final String path;
  const ArchiveScreen({super.key, required this.path});

  @override
  State<ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends State<ArchiveScreen> {
  late final arc = ArchiveFiles(widget.path);
  List<ArcEntry>? files;
  String error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await arc.list();
      int rank(ArcEntry e) => isVideo(e.name) ? 0 : (isAudio(e.name) ? 1 : 2);
      l.sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.path.toLowerCase().compareTo(b.path.toLowerCase()));
      if (!mounted) return;
      setState(() => files = l);
      // Ek hi video ho to seedha chala do
      final v = l.where((e) => isVideo(e.name)).toList();
      if (v.length == 1 && v.first.direct) _open(v.first);
    } catch (e) {
      if (mounted) setState(() => error = '$e'.replaceFirst('Exception: ', ''));
    }
  }

  void _say(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  /// Progress dikha kar nikalo. true = nikal aayi
  Future<bool> _extract(ArcEntry e, String out) async {
    final free = await Bg.free(File(out).parent.path);
    if (free >= 0 && free < e.size + (100 << 20)) {
      _say('Phone mein jagah kam hai: ${fmtBytes(e.size + (100 << 20))} chahiye, khaali ${fmtBytes(free)}');
      return false;
    }
    if (!mounted) return false;
    final job = ArchiveFiles(widget.path);
    final pct = ValueNotifier(0.0);
    final nav = Navigator.of(context, rootNavigator: true);
    var open = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: NX.card,
          title: const Text('Archive se nikal raha hoon...', style: TextStyle(fontSize: 16)),
          content: ValueListenableBuilder(
            valueListenable: pct,
            builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(e.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: NX.muted, fontSize: 12)),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: v > 0 ? v : null),
              const SizedBox(height: 4),
              Text('${(v * 100).round()}% • ${fmtBytes(e.size)}', style: TextStyle(color: NX.muted, fontSize: 12)),
            ]),
          ),
          actions: [TextButton(onPressed: job.cancel, child: const Text('Cancel'))],
        ),
      ),
    ).whenComplete(() => open = false);
    try {
      await job.extract(e, out, onProgress: (v) => pct.value = v);
      return true;
    } catch (x) {
      final t = '$x'.replaceFirst('Exception: ', '');
      if (mounted && t != 'Rok diya') _say(t);
      return false;
    } finally {
      if (open) nav.pop();
    }
  }

  Future<void> _open(ArcEntry e) async {
    if (e.locked) return _say('Is file par password laga hai, NexGrab isay nahi khol sakta');
    final nav = Navigator.of(context, rootNavigator: true);
    if (isMedia(e.name) && e.direct) {
      try {
        // Is ZIP ki baqi videos bhi list mein: agli / pichli
        final all = files!.where((x) => x.direct && isVideo(x.name) == isVideo(e.name) && isMedia(x.name)).toList();
        final s = await ZipStream.open(widget.path, all);
        await nav.push(MaterialPageRoute(
            builder: (_) => PlayerScreen(
                items: [for (final (i, x) in all.indexed) PlayItem(s.urls[i], x.name, id: '${widget.path}|${x.path}')],
                index: all.indexOf(e),
                onClose: s.close)));
      } catch (x) {
        if (mounted) _say('$x'.replaceFirst('Exception: ', ''));
      }
      return;
    }
    final out = '${(await ArchiveFiles.playDir()).path}${Platform.pathSeparator}${Downloads.safeName(e.name)}';
    if (!await _extract(e, out)) return;
    if (isMedia(e.name)) {
      await nav.push(MaterialPageRoute(builder: (_) => PlayerScreen(items: [PlayItem(out, e.name, file: out, id: '${widget.path}|${e.path}')])));
    } else if (mounted) {
      await openOutside(context, out);
    }
  }

  Future<void> _save(ArcEntry e) async {
    if (e.locked) return _say('Is file par password laga hai, NexGrab isay nahi khol sakta');
    final dir = await Downloads.saveDir();
    final to = Downloads.uniquePath(dir.path, Downloads.safeName(e.name));
    if (!await _extract(e, '$to.nxout')) return;
    await File('$to.nxout').rename(to);
    await Bg.gallery(to);
    if (mounted) _say('NexGrab folder mein aa gayi: ${e.name}');
  }

  @override
  Widget build(BuildContext context) {
    final l = files;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 48,
        titleSpacing: 0,
        title: Text(widget.path.split(RegExp(r'[/\\]')).last, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
      ),
      body: SafeArea(
        child: error.isNotEmpty
            ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(error, textAlign: TextAlign.center, style: TextStyle(color: NX.red))))
            : l == null
                ? const Center(child: CircularProgressIndicator())
                : l.isEmpty
                    ? Center(child: Text('Ye archive khaali hai', style: TextStyle(color: NX.muted)))
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
                        itemCount: l.length + 1,
                        itemBuilder: (_, i) => i == 0
                            ? Padding(
                                padding: const EdgeInsets.only(bottom: 6, left: 4),
                                child: Text(
                                    '${l.length} files, ${l.where((e) => isVideo(e.name)).length} video${l.where((e) => isAudio(e.name)).isEmpty ? '' : ', ${l.where((e) => isAudio(e.name)).length} audio'}',
                                    style: TextStyle(color: NX.muted, fontSize: 12)))
                            : _tile(l[i - 1]),
                      ),
      ),
    );
  }

  Widget _tile(ArcEntry e) {
    final v = isVideo(e.name), a = isAudio(e.name);
    return Card(
      color: NX.card,
      margin: const EdgeInsets.only(bottom: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: NX.line)),
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.only(left: 12, right: 4),
        leading: Icon(
            e.locked ? Icons.lock_rounded : (v ? Icons.play_circle_rounded : (a ? Icons.music_note_rounded : Icons.insert_drive_file_rounded)),
            color: v || a ? NX.green : NX.muted,
            size: v ? 32 : 26),
        title: Text(e.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(fmtBytes(e.size), style: TextStyle(color: NX.muted, fontSize: 11)),
        trailing: IconButton(
          tooltip: 'Bahar nikalo (NexGrab folder)',
          icon: Icon(Icons.file_download_outlined, color: NX.cyan, size: 21),
          onPressed: () => _save(e),
        ),
        onTap: () => _open(e),
      ),
    );
  }
}

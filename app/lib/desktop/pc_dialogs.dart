import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/api.dart';
import '../services/batch.dart';
import '../services/downloads.dart';
import '../services/extension_export.dart';
import '../services/settings.dart';
import '../theme.dart';
import '../widgets/nx_thumb.dart';
import 'pc_shell.dart';
import 'pc_win_host.dart';

/// IDM jaisi windows (sirf PC): download se pehle (naam / jagah), chalte hue (connections), mukammal (Open / Folder).
class PcDialogs {
  PcDialogs._();

  static final navKey = GlobalKey<NavigatorState>();

  static bool get askBefore => Settings.prefs.getBool('pc_ask') ?? true;
  static Future<void> setAskBefore(bool v) => Settings.prefs.setBool('pc_ask', v);
  static bool get showProgressBox => Settings.prefs.getBool('pc_progress_box') ?? true;
  static Future<void> setShowProgressBox(bool v) => Settings.prefs.setBool('pc_progress_box', v);
  static bool get showDoneBox => Settings.prefs.getBool('pc_done_box') ?? true;
  static Future<void> setShowDoneBox(bool v) => Settings.prefs.setBool('pc_done_box', v);

  static BuildContext? get _ctx => navKey.currentState?.overlay?.context;

  static const cats = ['General', 'Video', 'Music', 'Compressed', 'Programs', 'Documents'];

  static String category(String name) {
    final n = name.toLowerCase();
    bool ends(List<String> e) => e.any(n.endsWith);
    if (ends(['.mp4', '.mkv', '.webm', '.mov', '.avi', '.3gp', '.m4v', '.ts', '.flv'])) return 'Video';
    if (ends(['.mp3', '.m4a', '.wav', '.aac', '.flac', '.ogg', '.opus'])) return 'Music';
    if (ends(['.zip', '.rar', '.7z', '.iso', '.tar', '.gz', '.bz2', '.xz'])) return 'Compressed';
    if (ends(['.exe', '.msi', '.apk', '.bat', '.msix', '.appx'])) return 'Programs';
    if (ends(['.pdf', '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx', '.txt', '.csv', '.epub'])) return 'Documents';
    return 'General';
  }

  static IconData catIcon(String c) => switch (c) {
        'Video' => Icons.movie_rounded,
        'Music' => Icons.music_note_rounded,
        'Compressed' => Icons.folder_zip_rounded,
        'Programs' => Icons.apps_rounded,
        'Documents' => Icons.description_rounded,
        _ => Icons.insert_drive_file_rounded,
      };

  static Future<String> dirFor(String cat) async {
    final saved = Settings.prefs.getString('pc_dir_$cat');
    if (saved != null && saved.isNotEmpty) return saved;
    final base = (await Downloads.saveDir()).path;
    return cat == 'General' ? base : '$base${Platform.pathSeparator}$cat';
  }

  /// PC par har download yahan se: pehle IDM jaisa sawal (agar on ho), phir progress window.
  static Future<DownloadItem?> request(VideoInfo info, Quality q) async {
    if (!Platform.isWindows || !askBefore) {
      final it = Downloads.I.start(info, q);
      unawaited(_afterStart(it));
      return it;
    }
    AskAnswer? r;
    Object? win;
    if (PcWinHost.I.canOpen) (r, win) = await PcWinHost.I.ask(info, q);
    if (win == null) {
      // Alag window nahi ban saki: purana tareeqa, badi window ke andar
      final ctx = _ctx;
      if (ctx == null) return null;
      await PcShell.I.showMain();
      if (!ctx.mounted) return null;
      r = await showDialog<AskAnswer>(
        context: ctx,
        barrierDismissible: false,
        builder: (_) => _AskDialog(info: info, q: q),
      );
    }
    if (r == null) return null;
    final it = Downloads.I.start(info, q, dir: r.dir, name: r.name, later: r.later);
    if (r.limitOn) Downloads.I.setLimit(it, true, r.limitKb);
    if (r.later) {
      PcWinHost.I.close(win);
    } else {
      unawaited(_afterStart(it, win));
    }
    return it;
  }

  static Future<void> _afterStart(DownloadItem it, [Object? win]) async {
    if (!Platform.isWindows) return;
    if (!showProgressBox) return PcWinHost.I.close(win);
    await showProgress(it, win);
  }

  /// Seedhi file: asli naam + size server se (IDM jaisa). Na mile to khaali
  static Future<(String, String)> probe(String url) async {
    try {
      final r = await Dio(BaseOptions(connectTimeout: const Duration(seconds: 10), receiveTimeout: const Duration(seconds: 10)))
          .get<ResponseBody>(url,
              options: Options(
                responseType: ResponseType.stream,
                headers: {...?Downloads.extraHeaders[url], 'Range': 'bytes=0-0'},
                validateStatus: (s) => s != null && s < 400,
              ));
      // 200 = server poori file bhejne laga: rok do, warna window ke peeche poori file utarti rehti
      unawaited(r.data!.stream.listen(null, onError: (_) {}).cancel());
      final cr = r.headers.value('content-range') ?? '';
      final total = int.tryParse(cr.split('/').last.trim()) ?? int.tryParse(r.headers.value('content-length') ?? '') ?? 0;
      final cd = r.headers.value('content-disposition') ?? '';
      final m = RegExp(r"filename\*\s*=\s*(?:UTF-8|utf-8)''([^;]+)").firstMatch(cd) ?? RegExp(r'filename\s*=\s*"?([^";]+)"?').firstMatch(cd);
      var n = m?.group(1)?.trim() ?? '';
      try {
        n = Uri.decodeComponent(n);
      } catch (_) {}
      return (n, total > 1 ? _sizeLabel(total) : '');
    } catch (_) {
      return ('', '');
    }
  }

  static String guessName(VideoInfo info, Quality q) {
    final t = info.title.replaceAll(RegExp(r'[\\/:*?"<>|\n\r\t]'), ' ').trim();
    if (info.direct || RegExp(r'\.[A-Za-z0-9]{2,5}$').hasMatch(t)) return t;
    final id = q.id.toLowerCase();
    return '$t${id.contains('audio') || id.contains('mp3') ? '.mp3' : '.mp4'}';
  }

  static final Map<String, Route> _progress = {};

  /// Chalte download ki window (IDM "Download status")
  static Future<void> showProgress(DownloadItem it, [Object? win]) async {
    if (Platform.isWindows && await PcWinHost.I.progress(it, win)) return;
    if (PcWinHost.I.count >= PcWinHost.maxWindows) return; // bahut windows khuli hain: list mein dekhein
    if (Platform.isWindows) await PcShell.I.showMain();
    final nav = navKey.currentState, ctx = _ctx;
    if (nav == null || ctx == null) return;
    final old = _progress[it.id];
    if (old != null && old.isActive) return;
    final route = DialogRoute(context: ctx, builder: (_) => _ProgressDialog(item: it));
    _progress[it.id] = route;
    nav.push(route).whenComplete(() => _progress.remove(it.id));
  }

  /// Download mukammal: progress window band, "Download complete" kholo
  static Future<void> onDone(DownloadItem it) async {
    final nav = navKey.currentState;
    final r = _progress.remove(it.id);
    if (nav != null && r != null && r.isActive) nav.removeRoute(r);
    if (!Platform.isWindows) return;
    final box = showDoneBox && !Batch.started.contains(it.id);
    if (await PcWinHost.I.done(it, box) || !box || PcWinHost.I.count >= PcWinHost.maxWindows) return;
    await PcShell.I.showMain();
    final ctx = _ctx;
    if (ctx == null || !ctx.mounted) return;
    unawaited(showDialog(context: ctx, builder: (_) => _DoneDialog(item: it)));
  }

  // ---- Windows: file kholo (cmd window ke baghair - explorer/rundll32 GUI programs hain)
  static void _run(String exe, List<String> args, [void Function()? orElse]) {
    Process.start(exe, args).then((_) {}, onError: (_) => orElse?.call());
  }

  static void open(String p) => _run('explorer.exe', [p]);
  static void openWith(String p) => _run('rundll32.exe', ['shell32.dll,OpenAs_RunDLL', p], () => open(p));
  static void openFolder(String p) {
    if (File(p).existsSync()) {
      _run('explorer.exe', ['/select,', p], () => open(File(p).parent.path));
    } else {
      open(Directory(p).existsSync() ? p : File(p).parent.path);
    }
  }

  /// Extension: Downloads\NexGrab-Extension mein khula folder (net ki zaroorat nahi) + lagane ka tareeqa
  static Future<void> extension(BuildContext context) async {
    String? path;
    String? err;
    try {
      path = await ExtensionExport.export(askFolder: false);
    } catch (e) {
      err = '$e';
    }
    if (path != null) openFolder(path);
    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: NX.card,
        title: Text(path != null ? 'Extension tayyar ✓' : 'Extension nahi bani'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: path == null
                ? [Text(err ?? '')]
                : [
                    Text('Folder yahan rakh diya (khul bhi gaya):', style: TextStyle(color: NX.muted, fontSize: 13)),
                    const SizedBox(height: 4),
                    SelectableText(path, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 12),
                    const Text('Chrome / Edge mein lagayein:', style: TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    const Text('1.  Address bar mein  chrome://extensions  (Edge: edge://extensions)\n'
                        '2.  Upar "Developer mode" on karein\n'
                        '3.  "Load unpacked" dabayein aur upar wala NexGrab-Extension folder chunein',
                        style: TextStyle(height: 1.5, fontSize: 13)),
                  ],
          ),
        ),
        actions: [
          if (path != null)
            TextButton(
              onPressed: () => Clipboard.setData(const ClipboardData(text: 'chrome://extensions')),
              child: const Text('chrome://extensions copy'),
            ),
          FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Theek hai')),
        ],
      ),
    );
  }
}

String _sizeLabel(int b) => b > 0 ? '${fmtBytes(b)}  (${_comma(b)} bytes)' : '';
String _comma(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

// ======================= 1) Download se pehle =======================
class _AskDialog extends StatefulWidget {
  final VideoInfo info;
  final Quality q;
  const _AskDialog({required this.info, required this.q});
  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  final _name = TextEditingController();
  final _dir = TextEditingController();
  String _cat = 'General';
  bool _remember = false;
  bool _nameTouched = false;
  String _size = '';

  @override
  void initState() {
    super.initState();
    _name.text = PcDialogs.guessName(widget.info, widget.q);
    _cat = PcDialogs.category(_name.text);
    _size = widget.q.size ?? '';
    PcDialogs.dirFor(_cat).then((d) {
      if (mounted) setState(() => _dir.text = d);
    });
    if (widget.info.direct) _probe();
  }

  Future<void> _probe() async {
    final (name, size) = await PcDialogs.probe(widget.info.url);
    if (!mounted) return;
    setState(() {
      if (size.isNotEmpty) _size = size;
      if (name.isNotEmpty && !_nameTouched) {
        _name.text = name;
        _setCat(PcDialogs.category(name));
      }
    });
  }

  Future<void> _setCat(String c) async {
    _cat = c;
    final d = await PcDialogs.dirFor(c);
    if (mounted) setState(() => _dir.text = d);
  }

  Future<void> _browse() async {
    final d = await getDirectoryPath(initialDirectory: _dir.text, confirmButtonText: 'Yahan save karo');
    if (d != null) setState(() => _dir.text = d);
  }

  void _go(bool later) {
    final name = _name.text.trim();
    final dir = _dir.text.trim();
    if (_remember && dir.isNotEmpty) Settings.prefs.setString('pc_dir_$_cat', dir);
    Navigator.pop(context, AskAnswer(name, dir, later));
  }

  @override
  Widget build(BuildContext context) {
    final isVideo = !widget.info.direct;
    InputDecoration deco(String l) => InputDecoration(
          labelText: l,
          isDense: true,
          filled: true,
          fillColor: NX.card2,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
        );
    return AlertDialog(
      backgroundColor: NX.card,
      scrollable: true,
      titlePadding: const EdgeInsets.fromLTRB(22, 18, 22, 4),
      contentPadding: const EdgeInsets.fromLTRB(22, 10, 22, 4),
      title: Row(children: [
        Icon(Icons.download_rounded, color: NX.cyan),
        SizedBox(width: 8),
        Text('Download File Info', style: TextStyle(fontSize: 18)),
      ]),
      content: SizedBox(
        width: 680,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: TextEditingController(text: widget.info.url),
                    readOnly: true,
                    style: TextStyle(fontSize: 13, color: NX.muted),
                    decoration: deco('URL'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    key: ValueKey(_cat),
                    initialValue: _cat,
                    decoration: deco('Category'),
                    dropdownColor: NX.card2,
                    items: [for (final c in PcDialogs.cats) DropdownMenuItem(value: c, child: Text(c))],
                    onChanged: (c) => c == null ? null : _setCat(c),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _name,
                    decoration: deco('File ka naam'),
                    onChanged: (_) => _nameTouched = true,
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(controller: _dir, decoration: deco('Kahan save ho (folder)'))),
                    const SizedBox(width: 6),
                    SizedBox(
                      height: 44,
                      child: OutlinedButton(onPressed: _browse, child: const Text('...')),
                    ),
                  ]),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _remember,
                    onChanged: (v) => setState(() => _remember = v ?? false),
                    title: Text('"$_cat" ke liye ye folder yaad rakho', style: const TextStyle(fontSize: 13)),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 18),
            SizedBox(
              width: 170,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const SizedBox(height: 4),
                // Video ki tasveer (thumbnail), na ho to category ka icon
                if (widget.info.thumbnail.startsWith('http'))
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(width: 170, height: 96, child: NxThumb(widget.info.thumbnail)),
                  )
                else
                  Icon(PcDialogs.catIcon(_cat), size: 54, color: NX.violet),
                const SizedBox(height: 8),
                Text(_size.isEmpty ? (widget.info.direct ? 'Size dekh raha...' : '') : _size,
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: NX.muted)),
                if (isVideo) ...[
                  const SizedBox(height: 6),
                  Text(widget.q.label, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: NX.cyan)),
                ],
              ]),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(22, 6, 22, 16),
      actions: [
        OutlinedButton(onPressed: () => _go(true), child: const Text('Download Later')),
        FilledButton.icon(
          onPressed: () => _go(false),
          icon: const Icon(Icons.download_rounded, size: 18),
          label: const Text('Start Download'),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      ],
    );
  }
}

// ======================= 2) Chalta download =======================
class _ProgressDialog extends StatelessWidget {
  final DownloadItem item;
  const _ProgressDialog({required this.item});

  String _left(DownloadItem d) {
    if (d.speed <= 0 || d.total <= 0) return '-';
    final s = ((d.total - d.received) / d.speed).round();
    if (s < 60) return '$s sec';
    if (s < 3600) return '${s ~/ 60} min ${s % 60} sec';
    return '${s ~/ 3600} ghanta ${(s % 3600) ~/ 60} min';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Downloads.I,
      builder: (context, _) {
        final d = item;
        final p = d.progress;
        final pct = p == null ? '' : '${(p * 100).toStringAsFixed(1)}%';
        final status = switch (d.status) {
          DlStatus.queued => d.held ? 'Baad mein (Later)' : 'Line mein...',
          DlStatus.preparing => 'Connect ho raha hai...',
          DlStatus.downloading => d.stage == 'convert' ? 'MP4 bana raha hai...' : 'Data aa raha hai...',
          DlStatus.done => 'Mukammal ✓',
          DlStatus.failed => 'Fail: ${d.error}',
          DlStatus.cancelled => d.paused ? 'Ruka hua (Pause)' : 'Cancel',
        };
        Widget row(String k, String v, [Color? c]) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 150, child: Text(k, style: TextStyle(color: NX.muted, fontSize: 13))),
                Expanded(child: Text(v, style: TextStyle(fontSize: 13, color: c), maxLines: 2, overflow: TextOverflow.ellipsis)),
              ]),
            );
        final segs = d.segNeed.length == d.segGot.length ? d.segNeed.length : 0;
        final canPause = d.active;
        final canResume = !d.active && (d.paused || d.held || d.status == DlStatus.failed || d.status == DlStatus.cancelled);
        return AlertDialog(
          backgroundColor: NX.card,
          titlePadding: const EdgeInsets.fromLTRB(22, 18, 22, 0),
          contentPadding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
          title: Text('$pct ${d.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
          content: SizedBox(
            width: 600,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                row('URL', d.url),
                row('Status', status, d.status == DlStatus.failed ? NX.red : NX.cyan),
                row('File size', d.total > 0 ? fmtBytes(d.total) : '-'),
                row('Downloaded', '${fmtBytes(d.received)}${pct.isEmpty ? '' : '  ($pct)'}'),
                row('Transfer rate', d.speed > 0 ? '${fmtBytes(d.speed)}/sec' : '-'),
                row('Time left', _left(d)),
                row('Resume capability', d.resumable ? 'Haan' : (d.isYtdlp ? 'Haan (wahin se)' : 'Pata nahi')),
                if (d.path.isNotEmpty) row('Save as', d.path),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(value: p, minHeight: 14, backgroundColor: NX.card2, color: NX.green),
                ),
                if (segs > 1) ...[
                  const SizedBox(height: 10),
                  Text('Har connection ki progress ($segs ek saath)', style: TextStyle(fontSize: 12, color: NX.muted)),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 14,
                    child: Row(children: [
                      for (var i = 0; i < segs; i++)
                        Expanded(
                          flex: (d.segNeed[i] ~/ 1024).clamp(1, 1 << 30),
                          child: Container(
                            margin: const EdgeInsets.only(right: 2),
                            child: LinearProgressIndicator(
                              value: d.segNeed[i] > 0 ? (d.segGot[i] / d.segNeed[i]).clamp(0.0, 1.0) : 0.0,
                              minHeight: 14,
                              backgroundColor: NX.card2,
                              color: NX.cyan,
                            ),
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 150),
                    decoration: BoxDecoration(color: NX.card2, borderRadius: BorderRadius.circular(6)),
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      children: [
                        for (var i = 0; i < segs; i++)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                            child: Row(children: [
                              SizedBox(width: 36, child: Text('${i + 1}', style: TextStyle(fontSize: 12, color: NX.muted))),
                              SizedBox(width: 120, child: Text(fmtBytes(d.segGot[i]), style: const TextStyle(fontSize: 12))),
                              Text(
                                d.segGot[i] >= d.segNeed[i]
                                    ? 'Mukammal'
                                    : (d.status == DlStatus.downloading ? 'Data aa raha hai...' : '-'),
                                style: TextStyle(fontSize: 12, color: NX.muted),
                              ),
                            ]),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(22, 10, 22, 16),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Chhupao (Hide)')),
            if (canPause)
              OutlinedButton.icon(
                onPressed: () => Downloads.I.pause(d),
                icon: const Icon(Icons.pause_rounded, size: 18),
                label: const Text('Pause'),
              ),
            if (canResume)
              FilledButton.icon(
                onPressed: () => Downloads.I.resume(d),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Resume'),
              ),
            if (d.active)
              TextButton(
                onPressed: () {
                  Downloads.I.cancel(d);
                  Navigator.pop(context);
                },
                style: TextButton.styleFrom(foregroundColor: NX.red),
                child: const Text('Cancel'),
              ),
          ],
        );
      },
    );
  }
}

// ======================= 3) Mukammal =======================
class _DoneDialog extends StatefulWidget {
  final DownloadItem item;
  const _DoneDialog({required this.item});
  @override
  State<_DoneDialog> createState() => _DoneDialogState();
}

class _DoneDialogState extends State<_DoneDialog> {
  bool _never = false;

  void _close() {
    if (_never) PcDialogs.setShowDoneBox(false);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.item;
    return AlertDialog(
      backgroundColor: NX.card,
      title: Row(children: [
        Icon(Icons.check_circle_rounded, color: NX.green),
        SizedBox(width: 8),
        Text('Download complete', style: TextStyle(fontSize: 18)),
      ]),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Downloaded  ${_sizeLabel(d.total)}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            Text('Address', style: TextStyle(color: NX.muted, fontSize: 12)),
            SelectableText(d.url, maxLines: 2, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            Text('File yahan save hui', style: TextStyle(color: NX.muted, fontSize: 12)),
            SelectableText(d.path, style: const TextStyle(fontSize: 13)),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _never,
              onChanged: (v) => setState(() => _never = v ?? false),
              title: const Text('Ye window dobara na dikhao', style: TextStyle(fontSize: 13)),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(22, 4, 22, 16),
      actions: [
        FilledButton(
          onPressed: () {
            PcDialogs.open(d.path);
            _close();
          },
          child: const Text('Open'),
        ),
        OutlinedButton(
          onPressed: () {
            PcDialogs.openWith(d.path);
            _close();
          },
          child: const Text('Open with...'),
        ),
        OutlinedButton(
          onPressed: () {
            PcDialogs.openFolder(d.path);
            _close();
          },
          child: const Text('Open folder'),
        ),
        TextButton(onPressed: _close, child: const Text('Close')),
      ],
    );
  }
}

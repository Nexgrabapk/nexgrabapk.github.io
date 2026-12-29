import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import '../services/downloads.dart';
import '../theme.dart';
import 'pc_dialogs.dart';
import 'win_open.dart';

/// Chhoti alag window (IDM jaisi): poochhna -> chalta download -> mukammal. Sara kaam main NexGrab karti hai,
/// ye sirf dikhati hai aur button dabne ki khabar deti hai. Main app band ho to ye bhi band.
Future<void> runPcWindow(String conf) async {
  final c = (jsonDecode(conf) as Map).cast<String, dynamic>();
  NX.dark = c['dark'] == true;
  await windowManager.ensureInitialized();
  WebSocket ws;
  try {
    ws = await WebSocket.connect('ws://127.0.0.1:${c['port']}/${c['token']}').timeout(const Duration(seconds: 8));
  } catch (_) {
    exit(1);
  }
  runApp(_WinApp(ws, (c['slot'] as num).toInt()));
}

class _WinApp extends StatefulWidget {
  final WebSocket ws;
  final int slot;
  const _WinApp(this.ws, this.slot);
  @override
  State<_WinApp> createState() => _WinAppState();
}

class _WinAppState extends State<_WinApp> {
  Map<String, dynamic> ask = const {}, st = const {};
  String view = ''; // ask, run, done
  Size _size = Size.zero;

  final _name = TextEditingController(), _dir = TextEditingController(), _kb = TextEditingController(text: '500');
  final _kbFocus = FocusNode();
  String _cat = 'General', _sizeText = '';
  bool _touched = false, _remember = false, _limit = false, _never = false, _limitSet = false;
  bool _seen = false;
  String _title = '';

  void send(String cmd, [Map<String, dynamic> m = const {}]) => widget.ws.add(jsonEncode({'cmd': cmd, ...m}));

  @override
  void initState() {
    super.initState();
    widget.ws.listen((m) => _got((jsonDecode('$m') as Map).cast<String, dynamic>()), onDone: () => exit(0), onError: (_) => exit(0));
  }

  void _got(Map<String, dynamic> m) {
    switch (m['t']) {
      case 'ask':
        setState(() {
          ask = m;
          view = 'ask';
          _name.text = '${m['name']}';
          _cat = '${m['cat']}';
          _dir.text = '${(m['dirs'] as Map)[_cat]}';
          _sizeText = '${m['size']}';
        });
        _window(const Size(720, 392), 'Download File Info');
      case 'probe':
        setState(() {
          if ('${m['size']}'.isNotEmpty) _sizeText = '${m['size']}';
          if ('${m['name']}'.isNotEmpty && !_touched) {
            _name.text = '${m['name']}';
            _setCat(PcDialogs.category(_name.text));
          }
        });
      case 'state':
        final done = m['done'] == true;
        final fresh = view != (done ? 'done' : 'run');
        setState(() {
          st = m;
          view = done ? 'done' : 'run';
          if (!_limitSet || !_kbFocus.hasFocus) {
            _limitSet = true;
            _limit = m['limitOn'] == true;
            if (!_kbFocus.hasFocus) _kb.text = '${m['limitKb']}';
          }
        });
        final p = (m['pct'] as num?)?.toDouble();
        final t = done ? 'Download complete' : '${p == null ? '' : '${(p * 100).floor()}% '}${m['title']}';
        if (fresh) {
          _window(done ? const Size(600, 300) : Size(640, _runHeight), t);
        } else {
          final z = Size(640, _runHeight);
          if (!done && z != _size) {
            _size = z;
            windowManager.setSize(z);
          }
          if (t != _title) windowManager.setTitle(_title = t);
        }
      case 'front':
        _front();
      case 'close':
        exit(0);
    }
  }

  int get _segs {
    final a = (st['got'] as List?)?.length ?? 0, b = (st['need'] as List?)?.length ?? 0;
    return a == b ? a : 0;
  }

  double get _runHeight => _segs > 1 ? 560 : 392;

  Future<void> _window(Size z, String title) async {
    _size = z;
    _title = title;
    await windowManager.setMinimumSize(const Size(420, 240));
    await windowManager.setTitle(title);
    await windowManager.setSize(z);
    if (!_seen) {
      _seen = true;
      // Kai windows ek doosre ke bilkul upar na aayen
      try {
        final d = await screenRetriever.getPrimaryDisplay();
        final v = d.visibleSize ?? d.size, o = d.visiblePosition ?? Offset.zero;
        final s = widget.slot * 34.0;
        await windowManager.setPosition(Offset(o.dx + (v.width - z.width) / 2 + s, o.dy + (v.height - z.height) / 2 - 40 + s));
      } catch (_) {
        await windowManager.center();
      }
    }
    await _front();
  }

  /// Windows peeche se aane wali window ko samne nahi aane deta: ek pal ke liye "sab se upar"
  Future<void> _front() async {
    await windowManager.setAlwaysOnTop(true);
    await windowManager.show();
    await windowManager.focus();
    await windowManager.setAlwaysOnTop(false);
  }

  void _setCat(String c) {
    _cat = c;
    _dir.text = '${(ask['dirs'] as Map)[c]}';
  }

  int get _kbVal => (int.tryParse(_kb.text.trim()) ?? 500).clamp(20, 1 << 20);

  void _sendLimit() {
    if (view == 'run') send('limit', {'on': _limit, 'kb': _kbVal});
  }

  void _go(bool later) {
    send('start', {
      'name': _name.text, 'dir': _dir.text, 'cat': _cat, 'later': later, 'remember': _remember, //
      'limitOn': _limit, 'limitKb': _kbVal
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: NX.theme(),
      home: Scaffold(
        backgroundColor: NX.card,
        body: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
          child: switch (view) { 'ask' => _askView(), 'run' => _runView(), 'done' => _doneView(), _ => const SizedBox() },
        ),
      ),
    );
  }

  // ---- Speed limiter (IDM ka "Speed Limiter")
  Widget _limiter() => Row(children: [
        SizedBox(
          height: 30,
          width: 30,
          child: Checkbox(
            value: _limit,
            onChanged: (v) {
              setState(() => _limit = v ?? false);
              _sendLimit();
            },
          ),
        ),
        const Text('Speed limit', style: TextStyle(fontSize: 13)),
        const SizedBox(width: 10),
        SizedBox(
          width: 74,
          height: 30,
          child: TextField(
            controller: _kb,
            focusNode: _kbFocus,
            enabled: _limit,
            textAlign: TextAlign.center,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: NX.card2,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: NX.line)),
            ),
            onSubmitted: (_) => _sendLimit(),
            onTapOutside: (_) {
              if (_kbFocus.hasFocus) {
                _kbFocus.unfocus();
                _sendLimit();
              }
            },
          ),
        ),
        const SizedBox(width: 6),
        Text('KB/sec', style: TextStyle(fontSize: 13, color: NX.muted)),
        const SizedBox(width: 10),
        for (final v in const [100, 250, 500, 1000, 2000])
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () {
                setState(() {
                  _limit = true;
                  _kb.text = '$v';
                });
                _sendLimit();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                    border: Border.all(color: _limit && _kbVal == v ? NX.cyan : NX.line), borderRadius: BorderRadius.circular(6)),
                child: Text(v >= 1000 ? '${v ~/ 1000} MB' : '$v', style: TextStyle(fontSize: 12, color: _limit && _kbVal == v ? NX.cyan : NX.muted)),
              ),
            ),
          ),
      ]);

  Widget _box(TextEditingController c, String l, {bool ro = false, void Function(String)? on}) => TextField(
        controller: c,
        readOnly: ro,
        onChanged: on,
        style: TextStyle(fontSize: 13, color: ro ? NX.muted : null),
        decoration: InputDecoration(
          labelText: l,
          isDense: true,
          filled: true,
          fillColor: NX.card2,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
        ),
      );

  late final _url = TextEditingController(text: '${ask['url']}');

  Widget _askView() {
    final thumb = '${ask['thumb']}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(children: [
                const SizedBox(height: 4),
                _box(_url, 'URL', ro: true),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  key: ValueKey(_cat),
                  initialValue: _cat,
                  isDense: true,
                  dropdownColor: NX.card2,
                  decoration: InputDecoration(
                      labelText: 'Category',
                      isDense: true,
                      filled: true,
                      fillColor: NX.card2,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none)),
                  items: [for (final c in PcDialogs.cats) DropdownMenuItem(value: c, child: Text(c, style: const TextStyle(fontSize: 13)))],
                  onChanged: (c) => c == null ? null : setState(() => _setCat(c)),
                ),
                const SizedBox(height: 8),
                _box(_name, 'File ka naam', on: (_) => _touched = true),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: _box(_dir, 'Kahan save ho (folder)')),
                  const SizedBox(width: 6),
                  SizedBox(
                    height: 42,
                    child: OutlinedButton(
                      onPressed: () async {
                        final d = await getDirectoryPath(initialDirectory: _dir.text, confirmButtonText: 'Yahan save karo');
                        if (d != null && mounted) setState(() => _dir.text = d);
                      },
                      child: const Text('...'),
                    ),
                  ),
                ]),
                Row(children: [
                  SizedBox(width: 30, height: 30, child: Checkbox(value: _remember, onChanged: (v) => setState(() => _remember = v ?? false))),
                  Text('"$_cat" ke liye ye folder yaad rakho', style: const TextStyle(fontSize: 13)),
                ]),
                _limiter(),
              ]),
            ),
          ),
          const SizedBox(width: 16),
          SizedBox(
            width: 150,
            child: Column(children: [
              const SizedBox(height: 4),
              if (thumb.startsWith('http'))
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(thumb,
                      width: 150, height: 84, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Icon(PcDialogs.catIcon(_cat), size: 54, color: NX.violet)),
                )
              else
                Icon(PcDialogs.catIcon(_cat), size: 54, color: NX.violet),
              const SizedBox(height: 8),
              Text(_sizeText.isEmpty ? (ask['direct'] == true ? 'Size dekh raha...' : '') : _sizeText,
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: NX.muted)),
              if ('${ask['label']}'.isNotEmpty) Text('${ask['label']}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: NX.cyan)),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        OutlinedButton(onPressed: () => _go(true), child: const Text('Download Later')),
        const SizedBox(width: 8),
        FilledButton.icon(
          autofocus: true, // Enter = shuru
          onPressed: () => _go(false),
          icon: const Icon(Icons.download_rounded, size: 18),
          label: const Text('Start Download'),
        ),
        const SizedBox(width: 8),
        TextButton(onPressed: () => exit(0), child: const Text('Cancel')),
      ]),
    ]);
  }

  int _i(String k) => (st[k] as num?)?.toInt() ?? 0;

  String get _left {
    final v = _i('steady'), t = _i('total');
    if (v <= 0 || t <= 0) return '-';
    final s = (t - _i('received')) ~/ v;
    if (s < 60) return '$s sec';
    if (s < 3600) return '${s ~/ 60} min ${s % 60} sec';
    return '${s ~/ 3600} ghanta ${(s % 3600) ~/ 60} min';
  }

  Widget _row(String k, String v, [Color? c]) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 1.5),
        child: Row(children: [
          SizedBox(width: 130, child: Text(k, style: TextStyle(color: NX.muted, fontSize: 13))),
          Expanded(child: Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c))),
        ]),
      );

  Widget _runView() {
    final s = '${st['status']}', active = st['active'] == true;
    final p = (st['pct'] as num?)?.toDouble();
    final pct = p == null ? '' : '${(p * 100).toStringAsFixed(1)}%';
    final status = switch (s) {
      'queued' => st['held'] == true ? 'Baad mein (Later)' : ('${st['why']}'.isEmpty ? 'Line mein...' : 'Ruka: ${st['why']}, khud dobara'),
      'preparing' => 'Connect ho raha hai...',
      'downloading' => st['stage'] == 'zip' ? 'ZIP se video nikaal raha hai...' : st['stage'] == 'convert' ? 'MP4 bana raha hai...' : 'Data aa raha hai...',
      'failed' => 'Fail: ${st['error']}',
      _ => st['paused'] == true ? 'Ruka hua (Pause)' : 'Cancel',
    };
    final got = (st['got'] as List?)?.cast<num>() ?? const [], need = (st['need'] as List?)?.cast<num>() ?? const [];
    final n = _segs, files = _i('files');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('${st['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      _row('URL', '${st['url']}'),
      _row('Status', status, s == 'failed' ? NX.red : NX.cyan),
      _row('File size', _i('total') > 0 ? fmtBytes(_i('total')) : '-'),
      _row('Downloaded', '${fmtBytes(_i('received'))}${pct.isEmpty ? '' : '  ($pct)'}'),
      _row('Transfer rate', _i('speed') > 0 ? '${fmtBytes(_i('speed'))}/sec' : '-'),
      _row('Time left', _left),
      _row('Resume capability', st['resumable'] == true ? 'Haan' : 'Pata nahi'),
      if ('${st['path']}'.isNotEmpty) _row('Save as', '${st['path']}'),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(value: active || p != null ? p : 0, minHeight: 14, backgroundColor: NX.card2, color: NX.green),
      ),
      if (n > 1) ...[
        const SizedBox(height: 8),
        Text('Har connection ki progress ($n ek saath)', style: TextStyle(fontSize: 12, color: NX.muted)),
        const SizedBox(height: 4),
        SizedBox(
          height: 12,
          child: Row(children: [
            for (var i = 0; i < n; i++)
              Expanded(
                flex: (need[i] ~/ 1024).clamp(1, 1 << 30),
                child: Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: LinearProgressIndicator(
                      value: need[i] > 0 ? (got[i] / need[i]).clamp(0.0, 1.0) : 0, minHeight: 12, backgroundColor: NX.card2, color: NX.cyan),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: NX.card2, borderRadius: BorderRadius.circular(6)),
            child: ListView(padding: const EdgeInsets.symmetric(vertical: 4), children: [
              for (var i = 0; i < n; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1.5),
                  child: Row(children: [
                    SizedBox(width: 36, child: Text('${i + 1}', style: TextStyle(fontSize: 12, color: NX.muted))),
                    SizedBox(width: 110, child: Text(fmtBytes(got[i].toInt()), style: const TextStyle(fontSize: 12))),
                    Text(got[i] >= need[i] ? 'Mukammal' : (s == 'downloading' ? 'Data aa raha hai...' : '-'),
                        style: TextStyle(fontSize: 12, color: NX.muted)),
                  ]),
                ),
            ]),
          ),
        ),
      ] else
        const Spacer(),
      const SizedBox(height: 6),
      _limiter(),
      Row(children: [
        SizedBox(
          width: 30,
          height: 30,
          child: Checkbox(
            value: st['balancer'] == true,
            onChanged: (v) {
              setState(() => st = {...st, 'balancer': v});
              send('balancer', {'on': v});
            },
          ),
        ),
        const Text('Speed balancer', style: TextStyle(fontSize: 13)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(files > 1 ? '$files files chal rahi hain, speed sab mein barabar' : 'Kai files ek saath hon to speed barabar bante',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: NX.muted)),
        ),
      ]),
      const SizedBox(height: 4),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        TextButton(onPressed: () => exit(0), child: const Text('Chhupao (Hide)')),
        const SizedBox(width: 6),
        if (active && st['held'] != true)
          OutlinedButton.icon(onPressed: () => send('pause'), icon: const Icon(Icons.pause_rounded, size: 18), label: const Text('Pause'))
        else
          FilledButton.icon(onPressed: () => send('resume'), icon: const Icon(Icons.play_arrow_rounded, size: 18), label: const Text('Resume')),
        const SizedBox(width: 6),
        TextButton(
          onPressed: () async {
            if (active) send('cancel');
            await Future.delayed(const Duration(milliseconds: 150));
            exit(0);
          },
          style: TextButton.styleFrom(foregroundColor: NX.red),
          child: const Text('Cancel'),
        ),
      ]),
    ]);
  }

  String _openErr = '';
  late final String _app = WinOpen.appFor('${st['path']}');

  Widget _doneView() {
    final path = '${st['path']}';
    // Isi window se kholo: saamne yehi hai, to nayi window bhi saamne aati hai (peeche nahi chhupti)
    Future<void> act(String c) async {
      final err = switch (c) { 'open' => WinOpen.open(path), 'openWith' => WinOpen.openWith(path), 'folder' => WinOpen.reveal(path), _ => null };
      if (err != null) return setState(() => _openErr = err);
      if (_never) send('never');
      await Future.delayed(const Duration(milliseconds: 150));
      exit(0);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Icon(Icons.check_circle_rounded, color: NX.green),
        const SizedBox(width: 8),
        Expanded(child: Text('${st['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
      ]),
      const SizedBox(height: 8),
      Text('Downloaded  ${fmtBytes(_i('total'))}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Text('Address', style: TextStyle(color: NX.muted, fontSize: 12)),
      Text('${st['url']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
      const SizedBox(height: 6),
      Text('File yahan save hui', style: TextStyle(color: NX.muted, fontSize: 12)),
      Text('${st['path']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
      const SizedBox(height: 4),
      Text(_openErr.isNotEmpty ? _openErr : (_app.isEmpty ? 'Is type ki koi app nahi lagi: Open dabayein aur app chunein' : 'Khulegi: $_app'),
          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: _openErr.isNotEmpty ? NX.red : NX.cyan)),
      const Spacer(),
      Row(children: [
        SizedBox(width: 30, height: 30, child: Checkbox(value: _never, onChanged: (v) => setState(() => _never = v ?? false))),
        const Text('Ye window dobara na dikhao', style: TextStyle(fontSize: 13)),
      ]),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        FilledButton(autofocus: true, onPressed: () => act('open'), child: const Text('Open')),
        const SizedBox(width: 6),
        OutlinedButton(onPressed: () => act('openWith'), child: const Text('Open with...')),
        const SizedBox(width: 6),
        OutlinedButton(onPressed: () => act('folder'), child: const Text('Open folder')),
        const SizedBox(width: 6),
        TextButton(onPressed: () => act(''), child: const Text('Close')),
      ]),
    ]);
  }
}

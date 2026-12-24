import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../services/api.dart';
import '../services/downloads.dart';
import '../services/settings.dart';
import '../theme.dart';
import 'pc_dialogs.dart';

/// IDM jaisi ALAG windows: har download ki apni chhoti window (apna process), badi NexGrab window samne nahi aati.
/// Baat cheet sirf isi PC ke andar (127.0.0.1) aur har window ki apni khufia chabi (token) se.
class PcWinHost {
  PcWinHost._();
  static final I = PcWinHost._();
  static const maxWindows = 6;

  HttpServer? _srv;
  final _wins = <String, _Win>{};
  Timer? _tick;
  bool broken = false; // window ban hi nahi rahi (antivirus waghera): purana tareeqa

  bool get canOpen => Platform.isWindows && !broken && _wins.length < maxWindows;
  int get count => _wins.length;

  Future<void> _listen() async {
    if (_srv != null) return;
    final s = _srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    s.listen((r) async {
      final w = _wins[r.uri.path.replaceFirst('/', '')];
      // Browser ki koi website yahan nahi jur sakti
      if (w == null || w.ws != null || r.headers.value('origin') != null || !WebSocketTransformer.isUpgradeRequest(r)) {
        r.response.statusCode = 403;
        return r.response.close();
      }
      try {
        final ws = w.ws = await WebSocketTransformer.upgrade(r);
        ws.pingInterval = const Duration(seconds: 20);
        ws.listen((m) {
          try {
            w.got((jsonDecode('$m') as Map).cast<String, dynamic>());
          } catch (_) {}
        }, onDone: () => _gone(w), onError: (_) => _gone(w));
        if (!w.ready.isCompleted) w.ready.complete(true);
      } catch (_) {}
    });
    Downloads.I.addListener(_changed);
  }

  void _gone(_Win w) {
    _wins.remove(w.token);
    if (!w.answer.isCompleted) w.answer.complete(null);
  }

  void _changed() {
    _tick ??= Timer(const Duration(milliseconds: 300), () {
      _tick = null;
      for (final w in _wins.values) {
        if (w.item != null) w.send(_state(w.item!));
      }
    });
  }

  Future<_Win?> _open() async {
    if (!canOpen) return null;
    try {
      await _listen();
      final r = Random.secure();
      final token = [for (var i = 0; i < 32; i++) r.nextInt(36).toRadixString(36)].join();
      final w = _wins[token] = _Win(token);
      var n = 0;
      while (_wins.values.any((x) => x != w && x.slot == n)) {
        n++;
      }
      w.slot = n;
      final p = await Process.start(Platform.resolvedExecutable, const [],
          environment: {'NXWIN': jsonEncode({'port': _srv!.port, 'token': token, 'slot': n, 'dark': NX.dark})},
          mode: ProcessStartMode.detached);
      final ok = await w.ready.future.timeout(const Duration(seconds: 15), onTimeout: () => false);
      if (ok) return w;
      Process.killPid(p.pid);
      _wins.remove(token);
      broken = true;
    } catch (_) {
      broken = true;
    }
    return null;
  }

  static Map<String, dynamic> _state(DownloadItem d) => {
        't': 'state',
        'title': d.title,
        'url': d.url,
        'path': d.path,
        'status': d.status.name,
        'stage': d.stage,
        'error': d.error,
        'why': d.why,
        'received': d.received,
        'total': d.total,
        'pct': d.progress,
        'speed': d.speed,
        'steady': d.steady,
        'resumable': d.resumable || d.isYtdlp,
        'active': d.active,
        'held': d.held,
        'paused': d.paused,
        'got': d.segGot,
        'need': d.segNeed,
        'limitOn': d.limitOn,
        'limitKb': d.limitKb,
        'balancer': Settings.balancer,
        'fair': d.throttle.fair,
        'files': Downloads.I.items.where((e) => e.status == DlStatus.downloading).length,
        'done': d.status == DlStatus.done,
      };

  /// Download se pehle wali window. (jawab, window) - window null = nahi ban saki (purana tareeqa), jawab null = Cancel
  Future<(AskAnswer?, Object?)> ask(VideoInfo info, Quality q) async {
    final w = await _open();
    if (w == null) return (null, null);
    final name = PcDialogs.guessName(info, q);
    w.send({
      't': 'ask',
      'url': info.url,
      'name': name,
      'cat': PcDialogs.category(name),
      'dirs': {for (final c in PcDialogs.cats) c: await PcDialogs.dirFor(c)},
      'thumb': info.thumbnail,
      'size': q.size ?? '',
      'label': info.direct ? '' : q.label,
      'direct': info.direct,
    });
    if (info.direct) {
      unawaited(PcDialogs.probe(info.url).then((r) => w.send({'t': 'probe', 'name': r.$1, 'size': r.$2})));
    }
    return (await w.answer.future, w);
  }

  /// Progress window. [win] = ask wali window (wahi badal jati hai), warna nayi. false = nahi ban saki
  Future<bool> progress(DownloadItem it, [Object? win]) async {
    final old = _wins.values.where((w) => w.item?.id == it.id).firstOrNull;
    if (old != null) {
      old.send({'t': 'front'});
      return true;
    }
    final w = win is _Win && _wins.containsKey(win.token) ? win : await _open();
    if (w == null) return false;
    w.item = it;
    w.send(_state(it));
    return true;
  }

  void close(Object? win) {
    if (win is _Win) win.send({'t': 'close'});
  }

  /// Mukammal: khuli window khud "Download complete" ban jati hai
  Future<bool> done(DownloadItem it, bool show) async {
    final w = _wins.values.where((w) => w.item?.id == it.id).firstOrNull;
    if (!show) {
      close(w);
      return true;
    }
    if (w == null) return progress(it);
    w.send(_state(it));
    return true;
  }
}

class AskAnswer {
  final String name, dir;
  final bool later, limitOn;
  final int limitKb;
  AskAnswer(this.name, this.dir, this.later, {this.limitOn = false, this.limitKb = 500});
}

class _Win {
  _Win(this.token);
  final String token;
  int slot = 0;
  WebSocket? ws;
  DownloadItem? item;
  final ready = Completer<bool>();
  final answer = Completer<AskAnswer?>();

  void send(Map<String, dynamic> m) {
    try {
      ws?.add(jsonEncode(m));
    } catch (_) {}
  }

  void got(Map<String, dynamic> m) {
    final d = item, dl = Downloads.I;
    switch (m['cmd']) {
      case 'start':
        final dir = '${m['dir']}'.trim(), cat = '${m['cat']}';
        if (m['remember'] == true && dir.isNotEmpty && PcDialogs.cats.contains(cat)) Settings.prefs.setString('pc_dir_$cat', dir);
        if (!answer.isCompleted) {
          answer.complete(AskAnswer('${m['name']}'.trim(), dir, m['later'] == true,
              limitOn: m['limitOn'] == true, limitKb: (m['limitKb'] as num?)?.toInt() ?? 500));
        }
      case 'pause':
        if (d != null) dl.pause(d);
      case 'resume':
        if (d != null) dl.resume(d);
      case 'cancel':
        if (d != null) dl.cancel(d);
      case 'limit':
        if (d != null) dl.setLimit(d, m['on'] == true, (m['kb'] as num).toInt());
      case 'balancer':
        Settings.setBalancer(m['on'] == true).then((_) => PcWinHost.I._changed());
      case 'open':
        if (d != null) PcDialogs.open(d.path);
      case 'openWith':
        if (d != null) PcDialogs.openWith(d.path);
      case 'folder':
        if (d != null) PcDialogs.openFolder(d.path);
      case 'never':
        PcDialogs.setShowDoneBox(false);
    }
  }
}

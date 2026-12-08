import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// PC (Windows) par Tor: installer ke saath tor.exe + bridges (lyrebird, snowflake-client).
/// Pehle seedha, phir Snowflake -> Meek -> obfs4. Jo chala, agli dafa pehle wahi.
class DesktopTor {
  DesktopTor(this.onStatus);
  final void Function(Map<String, Object> s) onStatus;

  static const socks = 9160, http = 8228;
  int _socks = socks, _http = http;
  static const _order = ['direct', 'snowflake', 'meek', 'obfs4'];

  // Tor Browser ke built-in bridges
  static const _bridges = {
    'snowflake': [
      'snowflake 192.0.2.4:80 8838024498816A039FCBBAB14E6F40A0843051FA fingerprint=8838024498816A039FCBBAB14E6F40A0843051FA url=https://1098762253.rsc.cdn77.org/ fronts=app.datapacket.com,www.datapacket.com ice=stun:stun.epygi.com:3478,stun:stun.uls.co.za:3478,stun:stun.voipgate.com:3478,stun:stun.mixvoip.com:3478,stun:stun.telnyx.com:3478,stun:stun.hot-chilli.net:3478,stun:stun.fitautomation.net:3478,stun:stun.l.google.com:19302 utls-imitate=hellorandomizedalpn',
      'snowflake 192.0.2.3:80 2B280B23E1107BB62ABFC40DDCC8824814F80A72 fingerprint=2B280B23E1107BB62ABFC40DDCC8824814F80A72 url=https://1098762253.rsc.cdn77.org/ fronts=app.datapacket.com,www.datapacket.com ice=stun:stun.epygi.com:3478,stun:stun.uls.co.za:3478,stun:stun.voipgate.com:3478,stun:stun.mixvoip.com:3478,stun:stun.telnyx.com:3478,stun:stun.hot-chilli.net:3478,stun:stun.fitautomation.net:3478,stun:stun.l.google.com:19302 utls-imitate=hellorandomizedalpn',
    ],
    'meek': ['meek_lite 192.0.2.20:80 url=https://1603026938.rsc.cdn77.org front=www.phpmyadmin.net utls=HelloRandomizedALPN'],
    'obfs4': [
      'obfs4 51.222.13.177:80 5EDAC3B810E12B01F6FD8050D2FD3E277B289A08 cert=2uplIpLQ0q9+0qMFrK5pkaYRDOe460LL9WHBvatgkuRr/SL31wBOEupaMMJ6koRE6Ld0ew iat-mode=0',
      'obfs4 37.218.245.14:38224 D9A82D2F9C2F65A18407B1D2B764F130847F8B5D cert=bjRaMrr1BRiAW8IE9U5z27fQaYgOhX1UCmOpg2pFpoMvo6ZgQMzLsaTzzQNTlm7hNcb+Sg iat-mode=0',
      'obfs4 146.57.248.225:22 10A6CD36A537FCE513A322361547444B393989F0 cert=K1gDtDAIcUfeLqbstggjIw2rtgIKqdIhUlHp82XRqNSq/mtAjp1BIC9vHKJ2FAEpGssTPw iat-mode=0',
    ],
  };

  Process? _p;
  String state = 'off', mode = 'direct';
  int progress = 0, _gen = 0;
  final List<String> _tried = [], _log = [];
  Timer? _watch;

  static String get _dir => '${File(Platform.resolvedExecutable).parent.path}\\tor';
  static String _label(String m) => const {'direct': 'Seedha', 'snowflake': 'Snowflake', 'meek': 'Meek', 'obfs4': 'obfs4'}[m]!;

  void _emit() => onStatus({
        'state': state,
        'progress': progress,
        'socks': _socks,
        'http': _http,
        'mode': mode,
        'log': _log.join('\n'),
      });

  /// Port par asli SOCKS5 (Tor) jawab de raha hai?
  static Future<bool> _socksAlive(int port) async {
    try {
      final s = await Socket.connect(InternetAddress.loopbackIPv4, port, timeout: const Duration(seconds: 1));
      s.add([5, 1, 0]);
      final r = await s.first.timeout(const Duration(seconds: 1));
      s.destroy();
      return r.length >= 2 && r[0] == 5 && r[1] == 0;
    } catch (_) {
      return false;
    }
  }

  Future<void> start() async {
    if (state == 'on' || state == 'starting') return _emit();
    _tried.clear();
    _log.clear();
    // Purani app wala tareeqa: Tor Browser khula ho (9150) ya Orbot/Tor (9050) to wahi Tor
    for (final p in const [9150, 9050]) {
      if (await _socksAlive(p)) {
        _socks = p;
        _http = 0;
        mode = p == 9150 ? 'Tor Browser' : 'system Tor';
        state = 'on';
        progress = 100;
        return _emit();
      }
    }
    _socks = socks;
    _http = http;
    final f = File('${(await getApplicationSupportDirectory()).path}\\tor_mode.txt');
    final last = f.existsSync() ? f.readAsStringSync().trim() : 'direct';
    await _launch(_order.contains(last) ? last : 'direct');
  }

  Future<void> _launch(String m) async {
    final my = ++_gen;
    mode = m;
    _tried.add(m);
    state = 'starting';
    progress = 0;
    _emit();
    final tor = '$_dir\\tor\\tor.exe';
    if (!File(tor).existsSync()) {
      state = 'error';
      _log.add('tor.exe nahi mila - NexGrab dobara install karein');
      return _emit();
    }
    final data = '${(await getApplicationSupportDirectory()).path}\\tor_data';
    await Directory(data).create(recursive: true);
    final rc = StringBuffer()
      ..writeln('SocksPort $socks IsolateSOCKSAuth')
      ..writeln('HTTPTunnelPort $http')
      ..writeln('DataDirectory $data')
      ..writeln('MaxCircuitDirtiness 3600')
      // Jin mulkon mein umar-check qanoon hai wahan ke exit par video sites 451/403 deti hain
      ..writeln('ExcludeExitNodes {us},{gb},{fr},{au},{de},{it},{ca}')
      ..writeln('StrictNodes 0');
    final geo = '$_dir\\data\\geoip';
    if (File(geo).existsSync()) {
      rc
        ..writeln('GeoIPFile $geo')
        ..writeln('GeoIPv6File ${geo}6');
    }
    if (m != 'direct') {
      final pt = '$_dir\\tor\\pluggable_transports';
      final lyre = '$pt\\lyrebird.exe', snow = '$pt\\snowflake-client.exe';
      if (m == 'snowflake' && File(snow).existsSync()) {
        rc.writeln('ClientTransportPlugin snowflake exec $snow');
      } else if (File(lyre).existsSync()) {
        rc.writeln('ClientTransportPlugin meek_lite,obfs2,obfs3,obfs4,scramblesuit,webtunnel exec $lyre');
        if (m == 'snowflake') rc.writeln('ClientTransportPlugin snowflake exec $lyre');
      } else {
        _log.add('${_label(m)}: bridge program nahi mila');
        return _next(my);
      }
      rc.writeln('UseBridges 1');
      for (final b in _bridges[m]!) {
        rc.writeln('Bridge $b');
      }
    }
    final rcFile = File('$data\\torrc');
    await rcFile.writeAsString(rc.toString());
    try {
      _p = await Process.start(tor, ['-f', rcFile.path], workingDirectory: '$_dir\\tor', mode: ProcessStartMode.detachedWithStdio);
    } catch (e) {
      _log.add('${_label(m)}: Tor shuru nahi hua');
      return _next(my);
    }
    final t0 = DateTime.now();
    var best = 0, bestAt = t0;
    _p!.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
      if (my != _gen) return;
      final x = RegExp(r'Bootstrapped (\d+)%').firstMatch(l);
      if (x != null) {
        progress = int.parse(x.group(1)!);
        if (progress > best) {
          best = progress;
          bestAt = DateTime.now();
        }
        if (progress >= 100) {
          state = 'on';
          _watch?.cancel();
          getApplicationSupportDirectory().then((d) => File('${d.path}\\tor_mode.txt').writeAsString(m));
        }
        _emit();
      }
    }, onError: (_) {});
    _p!.stderr.drain<void>().catchError((_) {});
    _watch?.cancel();
    _watch = Timer.periodic(const Duration(seconds: 2), (t) {
      if (my != _gen || state != 'starting') return t.cancel();
      final now = DateTime.now();
      final limit = m == 'direct' ? 50 : 240, stall = m == 'direct' ? 25 : 75;
      if ((now.difference(t0).inSeconds > limit && now.difference(bestAt).inSeconds > stall) ||
          now.difference(t0).inSeconds > 420) {
        t.cancel();
        _log.add('${_label(m)}: $best% par ruka');
        _next(my);
      }
    });
  }

  void _kill() {
    final p = _p;
    _p = null;
    if (p != null) {
      try {
        Process.start('taskkill', ['/PID', '${p.pid}', '/T', '/F'], mode: ProcessStartMode.detached);
      } catch (_) {
        p.kill();
      }
    }
  }

  Future<void> _next(int my) async {
    if (my != _gen) return;
    _kill();
    final m = _order.where((x) => !_tried.contains(x)).firstOrNull;
    if (m == null) {
      state = 'error';
      progress = 0;
      return _emit();
    }
    await Future.delayed(const Duration(milliseconds: 1500));
    if (state == 'off') return;
    await _launch(m);
  }

  void stop() {
    _gen++;
    _socks = socks;
    _http = http;
    _watch?.cancel();
    _kill();
    state = 'off';
    progress = 0;
    _emit();
  }
}

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:socks5_proxy/socks_client.dart';

import 'tor_desktop.dart';

/// App ke andar wala Tor (Android). Orbot ki zaroorat nahi.
class Tor extends ChangeNotifier {
  Tor._() {
    if (Platform.isAndroid) {
      _ch.setMethodCallHandler((call) async {
        if (call.method == 'status') _apply(call.arguments);
      });
    }
  }
  static final Tor I = Tor._();
  late final DesktopTor _pc = DesktopTor(_apply);
  static const _ch = MethodChannel('nexgrab/tor');

  String state = 'off'; // off, starting, on, error
  int progress = 0;
  int socksPort = 9150;
  bool webProxy = false;

  bool get supported => Platform.isAndroid || Platform.isWindows;
  /// Tor ka HTTP tunnel (CONNECT) - site ka naam Tor khud dhoondta hai (Pakistan ka DNS block nahi lagta)
  int httpPort = 8218;
  /// socks5h = website ka naam bhi Tor ke andar resolve ho (warna mulk ka DNS ghalat IP deta hai -> 403/404)
  String get proxyUrl => 'socks5h://127.0.0.1:$socksPort';
  /// Har download ka apna Tor raasta (IP poore download mein same rahe). Naya key = naya IP.
  String proxyFor(String key) => 'socks5h://nx${key.hashCode.abs()}:x@127.0.0.1:$socksPort';
  /// direct / snowflake / meek / obfs4
  String mode = 'direct';
  /// Har raaste ka nateeja (kahan atka)
  String log = '';
  bool get isOn => state == 'on';
  bool get isStarting => state == 'starting';

  void _apply(dynamic a) {
    if (a is! Map) return;
    final was = state;
    state = (a['state'] ?? state).toString();
    // Tor on hote hi browser bhi khud Tor se chale (alag button dabane ki zaroorat nahi)
    if (was != 'on' && state == 'on' && !webProxy) setWebProxy(true);
    if (was == 'on' && state != 'on' && webProxy) setWebProxy(false);
    progress = (a['progress'] is int) ? a['progress'] as int : progress;
    if (a['socks'] is int) socksPort = a['socks'] as int;
    if (a['mode'] is String) mode = a['mode'] as String;
    if (a['http'] is int) httpPort = a['http'] as int;
    if (a['log'] is String) log = a['log'] as String;
    notifyListeners();
  }

  Future<void> start() async {
    if (!supported) return;
    if (Platform.isWindows) return _pc.start();
    try {
      _apply(await _ch.invokeMethod('start'));
    } catch (_) {
      state = 'error';
      notifyListeners();
    }
  }

  Future<void> stop() async {
    if (!supported) return;
    if (Platform.isWindows) return _pc.stop();
    try {
      if (webProxy) await setWebProxy(false);
      _apply(await _ch.invokeMethod('stop'));
    } catch (_) {}
  }

  /// Tor ready hone tak intezar (max [timeout]).
  Future<bool> ensure({Duration timeout = const Duration(minutes: 5)}) async {
    if (!supported) return false;
    if (isOn) return true;
    if (!isStarting) await start();
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      if (isOn) return true;
      if (state == 'error' || state == 'off') return false;
      await Future.delayed(const Duration(milliseconds: 500));
    }
    return isOn;
  }

  /// Browser (WebView) ki saari traffic Tor se.
  Future<bool> setWebProxy(bool on) async {
    if (!Platform.isAndroid) return false; // PC par apna Chrome hai
    try {
      final ok = await _ch.invokeMethod<bool>('webProxy', {'on': on}) ?? false;
      webProxy = on && ok;
      notifyListeners();
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// Tor sach mein chal raha hai? check.torproject.org se pooch kar batata hai.
  Future<String> test() async {
    if (!isOn) return 'Tor abhi on nahi hai';
    try {
      final r = await dio(receiveTimeout: const Duration(seconds: 60))
          .get('https://check.torproject.org/api/ip');
      final d = r.data;
      if (d is Map) {
        return d['IsTor'] == true
            ? 'Tor kaam kar raha hai ✓  (IP: ${d['IP']})'
            : 'Connection Tor se nahi guzra (IP: ${d['IP']})';
      }
      return 'Jawab samajh nahi aaya';
    } catch (e) {
      return 'Tor se rabta nahi hua: ${e.toString().split('\n').first}';
    }
  }

  /// Tor ke raaste chalne wala Dio.
  Dio dio({Duration? receiveTimeout}) {
    final d = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 90),
      receiveTimeout: receiveTimeout ?? const Duration(minutes: 15),
      headers: {'User-Agent': 'Mozilla/5.0 (Android) NexGrab'},
    ));
    d.httpClientAdapter = IOHttpClientAdapter(createHttpClient: () {
      final c = HttpClient();
      if (httpPort > 0) {
        c.findProxy = (_) => 'PROXY 127.0.0.1:$httpPort';
      } else {
        // Tor Browser / Orbot ka Tor: sirf SOCKS
        SocksTCPClient.assignToHttpClient(c, [ProxySettings(InternetAddress.loopbackIPv4, socksPort)]);
      }
      return c;
    });
    return d;
  }
}

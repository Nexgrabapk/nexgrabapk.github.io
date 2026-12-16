import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:webview_flutter/webview_flutter.dart';

/// YouTube ki JS paheli (challenge) phone ke Chrome engine (WebView / V8) mein - QuickJS se kai guna tez.
/// yt-dlp ka plugin (assets/ytplugins) paheli ka script yahan 127.0.0.1 par bhejta hai; hum usay WebView ke
/// andar ek Worker mein chala kar jawab dete hain. Kuch bhi ghalat ho to yt-dlp khud QuickJS par chala jata hai.
class JscWeb {
  JscWeb._();

  static HttpServer? _srv;
  static String _key = '';
  static WebViewController? _wv;
  static Completer<void>? _ready;
  static final Map<int, Completer<String>> _wait = {};
  static int _n = 0;

  /// "port;key" - yt-dlp ko dena hai. Server na chale to null (phir sirf QuickJS).
  static Future<String?> arg() async {
    if (!Platform.isAndroid) return null;
    try {
      if (_srv == null) {
        final r = Random.secure();
        _key = List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
        final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        s.listen(_handle);
        _srv = s;
      }
      return '${_srv!.port};$_key';
    } catch (_) {
      return null;
    }
  }

  static Future<void> _handle(HttpRequest q) async {
    try {
      if (q.method != 'POST' || q.uri.path != '/jsc' || q.headers.value('X-Key') != _key) {
        q.response.statusCode = 403;
        await q.response.close();
        return;
      }
      final code = await utf8.decoder.bind(q).join();
      final out = await _solve(code).timeout(const Duration(seconds: 40));
      q.response.headers.contentType = ContentType('application', 'json', charset: 'utf-8');
      q.response.write(out);
    } catch (e) {
      q.response.statusCode = 500;
      q.response.write('$e');
    }
    await q.response.close();
  }

  // Worker mein chalao: wahan window/document nahi (deno / node jaisa mahol), aur screen atakti nahi
  static const _page = r'''<!doctype html><html><head><script>
function nxRun(id, code) {
  var done = false;
  function send(o) { if (done) return; done = true; try { w.terminate(); } catch (e) {} NxJsc.postMessage(id + '|' + o); }
  var pre = 'var console={log:function(x){postMessage(String(x))},warn:function(){},error:function(){},info:function(){},debug:function(){}};\n';
  var body = pre + 'try{\n' + code + '\n}catch(e){postMessage(JSON.stringify({type:"error",error:String(e&&e.message||e)}))}';
  var w;
  try {
    w = new Worker(URL.createObjectURL(new Blob([body], {type: 'text/javascript'})));
  } catch (e) { NxJsc.postMessage(id + '|' + JSON.stringify({type: 'error', error: 'worker: ' + e})); return; }
  setTimeout(function () { send(JSON.stringify({type: 'error', error: 'timeout'})); }, 35000);
  w.onmessage = function (e) {
    var o = String(e.data);
    // Bara "preprocessed_player" wapas nahi chahiye (yt-dlp use nahi karta)
    try { var j = JSON.parse(o); delete j.preprocessed_player; o = JSON.stringify(j); } catch (x) {}
    send(o);
  };
  w.onerror = function (e) { send(JSON.stringify({type: 'error', error: 'worker: ' + (e && e.message)})); };
}
</script></head><body></body></html>''';

  static Future<void> _init() async {
    if (_ready != null) return _ready!.future;
    final c = Completer<void>();
    _ready = c;
    try {
      final wv = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..addJavaScriptChannel('NxJsc', onMessageReceived: (m) {
          final s = m.message;
          final i = s.indexOf('|');
          if (i <= 0) return;
          final w = _wait.remove(int.tryParse(s.substring(0, i)) ?? -1);
          if (w != null && !w.isCompleted) w.complete(s.substring(i + 1));
        })
        ..setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
          if (!c.isCompleted) c.complete();
        }));
      await wv.loadHtmlString(_page, baseUrl: 'https://nexgrab.localhost/');
      _wv = wv;
      await c.future.timeout(const Duration(seconds: 15));
    } catch (e) {
      _ready = null; // agli dafa dobara koshish
      rethrow;
    }
  }

  static Future<String> _solve(String code) async {
    await _init();
    final id = ++_n;
    final w = Completer<String>();
    _wait[id] = w;
    try {
      await _wv!.runJavaScript('nxRun($id, ${jsonEncode(code)});');
      return await w.future.timeout(const Duration(seconds: 38));
    } finally {
      _wait.remove(id);
    }
  }
}

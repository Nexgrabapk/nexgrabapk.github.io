import 'dart:async';
import 'dart:io';

import 'package:webview_flutter/webview_flutter.dart';

/// Instagram account wali request: usi WebView (browser) ke andar se jis mein user ne login kiya.
/// Bahar ke program (Dio) se cookie bhejne par Instagram ise "doosra device" samajh kar login khatam kar deta tha.
class IgWeb {
  IgWeb._();

  static const ua = 'Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/131.0.0.0 Mobile Safari/537.36';

  static WebViewController? _c;
  static Completer<void>? _ready;
  static Completer<String>? _reply;

  static Future<WebViewController> _page() async {
    if (_c != null && _ready != null) {
      await _ready!.future;
      return _c!;
    }
    final ready = Completer<void>();
    _ready = ready;
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(ua)
      ..addJavaScriptChannel('NxIg', onMessageReceived: (m) {
        final r = _reply;
        if (r != null && !r.isCompleted) r.complete(m.message);
      })
      ..setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
        if (!ready.isCompleted) ready.complete();
      }));
    _c = c;
    // Instagram ka apna halka page: is origin par fetch -> login cookies browser khud lagata hai
    await c.loadRequest(Uri.parse('https://www.instagram.com/robots.txt'));
    await ready.future.timeout(const Duration(seconds: 20), onTimeout: () {});
    return c;
  }

  /// /api/v1/media/<id>/info/ ka jawab (JSON text), browser ke andar se. Android ke ilawa null.
  static Future<String?> mediaInfo(String id) async {
    if (!Platform.isAndroid) return null;
    final c = await _page();
    final reply = Completer<String>();
    _reply = reply;
    await c.runJavaScript('''
(function(){
  var m=document.cookie.match(/csrftoken=([^;]+)/);
  fetch('/api/v1/media/$id/info/',{credentials:'include',headers:{
    'X-IG-App-ID':'1217981644879628','X-CSRFToken':m?m[1]:'','X-Requested-With':'XMLHttpRequest','X-ASBD-ID':'129477','Accept':'*/*'}})
  .then(function(r){return r.text().then(function(t){NxIg.postMessage(r.status+'\\n'+t)})})
  .catch(function(e){NxIg.postMessage('0\\n'+e)});
})();''');
    return reply.future.timeout(const Duration(seconds: 25));
  }
}

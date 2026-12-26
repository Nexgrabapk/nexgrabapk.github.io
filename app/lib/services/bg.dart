import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';

import 'media_date.dart';

/// Downloads ke dauran app background mein band na ho (notification + progress bar).
class Bg {
  Bg._();
  static const _ch = MethodChannel('nexgrab/bg');
  /// App ki screen saamne hai?
  static bool get front {
    final s = WidgetsBinding.instance.lifecycleState;
    return s == null || s == AppLifecycleState.resumed || s == AppLifecycleState.inactive;
  }

  static bool _running = false;
  static bool _asked = false;
  static DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  static String _lastKey = '';
  static Timer? _stopT;
  static int _holds = 0, _lastActive = 0;

  /// Download ke ilawa kaam (Grab par details nikalna) ke dauran bhi app ko background mein zinda rakho
  static void hold(bool on) {
    _holds = max(0, _holds + (on ? 1 : -1));
    update(_lastActive, title: 'NexGrab', force: on);
  }

  /// App shuru hui aur koi download baqi nahi: phone ki dobara chalai hui service band
  static Future<void> idle() async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('stop');
    } catch (_) {}
  }

  /// [progress] 0-100, ya -1 jab pata na ho.
  static Future<void> update(int active0, {String title = 'NexGrab', int progress = -1, bool force = false}) async {
    if (!Platform.isAndroid) return;
    _lastActive = active0;
    final active = active0 + _holds;
    try {
      if (active > 0) {
        _stopT?.cancel();
        _stopT = null;
        if (!_asked) {
          _asked = true;
          try {
            if ((await Permission.notification.status).isDenied) {
              await Permission.notification.request();
            }
          } catch (_) {}
          // Battery optimization band - taake phone background mein download na rokay
          try {
            await _ch.invokeMethod('battery');
          } catch (_) {}
        }
        final text = active0 == 0
            ? 'Video ki details nikal rahi hai...'
            : active0 == 1
            ? (progress >= 0 ? '$progress% ho gaya' : 'Download ho raha hai...')
            : '$active0 downloads chal rahe hain${progress >= 0 ? ' • $progress%' : ''}';
        final key = '$active|$title|$progress';
        final now = DateTime.now();
        if (!force && key == _lastKey) return;
        if (!force && _running && now.difference(_last).inMilliseconds < 1000) return;
        _last = now;
        _lastKey = key;
        _running = await _ch.invokeMethod<bool>('start', {'text': text, 'title': title, 'progress': progress}) == true;
      } else if (_running && _stopT == null) {
        // Foran band mat karo: retry / doosra raasta shuru hone tak ek lamha 0 hota hai. Band ho gayi to
        // Android 12+ background se dobara shuru nahi karne deta -> app jam jati, download ruk jata.
        _stopT = Timer(const Duration(seconds: 30), () async {
          _stopT = null;
          try {
            await _ch.invokeMethod('stop');
          } catch (_) {}
          _running = false;
          _lastKey = '';
        });
      }
    } catch (_) {}
  }

  /// Phone ki wo pabandiyan jo app ke peeche hone par speed girati hain. Khaali = koi nahi
  static Future<(String, List<String>)> state() async {
    if (!Platform.isAndroid) return ('', const <String>[]);
    try {
      final m = await _ch.invokeMethod<Map>('bgState') ?? {};
      return (
        '${m['model']}, Android SDK ${m['sdk']}, ${m['wifi'] == true ? 'WiFi' : 'Mobile data'}',
        [
          if (m['battery'] != true) 'battery optimization on',
          if (m['restricted'] == true) 'background par pabandi',
          if (m['saver'] == true) 'battery saver on',
          if (m['data'] == true) 'data saver on',
        ]
      );
    } catch (_) {
      return ('', const <String>[]);
    }
  }

  /// Khaali jagah (bytes). Pata na chale to -1
  static Future<int> free(String dir) async {
    if (!Platform.isAndroid) return -1;
    try {
      return await _ch.invokeMethod<int>('free', {'path': dir}) ?? -1;
    } catch (_) {
      return -1;
    }
  }

  /// Download/NexGrab ki saari files, pichli install wali bhi. null = ijazat nahi mili
  static Future<List<Map>?> oldList({bool ask = false}) async => (await _ch.invokeMethod<List>('oldList', {'ask': ask}))?.cast<Map>();

  static Future<int> oldDelete(List<String> uris) async => await _ch.invokeMethod<int>('oldDelete', {'uris': uris}) ?? 0;

  static Exception _arcErr(PlatformException e) {
    final m = (e.message ?? '').toLowerCase();
    if (m.contains('encrypt') || m.contains('passphrase') || m.contains('password')) {
      return Exception('Is archive par password laga hai, NexGrab isay nahi khol sakta');
    }
    if (m.contains('rok diya')) return Exception('Rok diya');
    return Exception('Archive nahi khul saki, adhoori ya kharab ho sakti hai (${e.message})');
  }

  static Future<List<Map>> arcList(String path) async {
    try {
      return (await _ch.invokeMethod<List>('arcList', {'path': path}) ?? const []).cast<Map>();
    } on PlatformException catch (e) {
      throw _arcErr(e);
    }
  }

  static Future<void> arcExtract(String path, String name, String out) async {
    try {
      await _ch.invokeMethod('arcExtract', {'path': path, 'name': name, 'out': out});
    } on PlatformException catch (e) {
      throw _arcErr(e);
    }
  }

  /// Player ke ishare: (awaz, roshni) 0..1, phone ki asli
  static Future<(double?, double?)> screen() async {
    try {
      final m = await _ch.invokeMethod<Map>('screen');
      return ((m?['vol'] as num?)?.toDouble(), (m?['bright'] as num?)?.toDouble());
    } catch (_) {
      return (null, null);
    }
  }

  static void setVol(double v) => _ch.invokeMethod('setVol', {'v': v}).catchError((_) => null);

  /// Sirf is app ki screen ki roshni; -1 = wapas phone wali
  static void setBright(double v) => _ch.invokeMethod('setBright', {'v': v}).catchError((_) => null);

  static void arcStop() => _ch.invokeMethod('arcStop').catchError((_) => null);

  /// Nayi video / tasveer: aaj ki tareekh laga kar Gallery ko batao, taake WhatsApp mein sab se upar aaye
  static Future<void> gallery(String path) async {
    if (!Platform.isAndroid) return;
    try {
      await MediaDate.stampNow(path);
    } catch (_) {}
    await scan(path);
  }

  /// Files app mein folder kholo: folder / app (folder khud chunna hoga) / khaali
  static Future<String> openFolder(String dir) async {
    try {
      return await _ch.invokeMethod<String>('openFolder', {'path': dir}) ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Nayi file Gallery / WhatsApp mein dikhe.
  static Future<void> scan(String path) async {
    if (!Platform.isAndroid || path.isEmpty) return;
    try {
      await _ch.invokeMethod('scan', {'path': path});
    } catch (_) {}
  }

  /// Video ka ek frame tasveer bana kar [out] mein (thumbnail)
  static Future<bool> thumb(String video, String out) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>('thumb', {'path': video, 'out': out}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// App ke Browser ki cookies is site ke liye ("a=b; c=d")
  static Future<String> cookies(String url) async {
    if (!Platform.isAndroid) return '';
    try {
      return await _ch.invokeMethod<String>('cookies', {'url': url}) ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Android Download Manager se file (update APK). id wapas.
  static Future<int> sysDownload(String url, String name, String title) async {
    return await _ch.invokeMethod<int>('sysdl', {'url': url, 'name': name, 'title': title}) ?? 0;
  }

  /// {status: 1 pending,2 running,4 paused,8 done,16 failed, done, total, path}
  static Future<Map> sysStatus(int id) async {
    return await _ch.invokeMethod<Map>('sysdlStatus', {'id': id}) ?? {};
  }

  /// Is version tak ke purane update downloads + APK files hatao
  static Future<void> sysCleanup(String cur) async {
    try {
      await _ch.invokeMethod('sysdlCleanup', {'cur': cur});
    } catch (_) {}
  }

  static Future<void> sysCancel(int id) async {
    try {
      await _ch.invokeMethod('sysdlCancel', {'id': id});
    } catch (_) {}
  }

  /// Is site ka account hatao (cookies saaf)
  /// App browser se aane wali file (WebView download): {url, name, ua, cookie, referer, size, mime}
  static void Function(Map m)? onWebDownload;
  static bool _hooked = false;

  static Future<void> hookDownloads() async {
    if (!Platform.isAndroid) return;
    if (!_hooked) {
      _hooked = true;
      _ch.setMethodCallHandler((c) async {
        if (c.method == 'webDownload' && c.arguments is Map) onWebDownload?.call(c.arguments as Map);
        return null;
      });
    }
    try {
      await _ch.invokeMethod('hookDownloads');
    } catch (_) {}
  }

  static Future<void> flushCookies() async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('flushCookies');
    } catch (_) {}
  }

  static Future<void> clearCookies(String url) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('clearCookies', {'url': url});
    } catch (_) {}
  }
}

import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import '../config.dart';

class Settings {
  Settings._();
  static late SharedPreferences _p;

  static Future<void> init() async {
    _p = await SharedPreferences.getInstance();
  }

  static SharedPreferences get prefs => _p;

  static String get server {
    var s = _p.getString('server') ?? AppConfig.defaultServer;
    // Purana band server (Hugging Face) -> naya
    if (s.contains('hf.space')) s = AppConfig.defaultServer;
    return s.endsWith('/') ? s.substring(0, s.length - 1) : s;
  }

  static Future<void> setServer(String v) async {
    final t = v.trim();
    if (t.isEmpty) {
      await _p.remove('server');
    } else {
      await _p.setString('server', t);
    }
  }

  /// Ek waqt mein kitne downloads (1-5)
  static int get maxParallel => (_p.getInt('maxParallel') ?? 3).clamp(1, 5);
  static Future<void> setMaxParallel(int v) => _p.setInt('maxParallel', v);

  /// Ek file kitne hisson mein ek saath (IDM jaisa), 1-8
  static int get connections => (_p.getInt('connections') ?? 4).clamp(1, 8);
  static Future<void> setConnections(int v) => _p.setInt('connections', v);

  /// Kai files ek saath hon to speed sab mein barabar. Phone par khud band: wahan speed pehle hi barabar bant'ti hai
  static bool get balancer => _p.getBool('balancer') ?? !Platform.isAndroid;
  static Future<void> setBalancer(bool v) => _p.setBool('balancer', v);

  /// Direct downloads bhi Tor se
  static bool get torDownloads => _p.getBool('torDownloads') ?? false;
  static Future<void> setTorDownloads(bool v) => _p.setBool('torDownloads', v);

  /// Video hamesha H.264 + AAC MP4 (har phone / WhatsApp par chale)
  static bool get h264 => _p.getBool('h264') ?? true;
  static Future<void> setH264(bool v) => _p.setBool('h264', v);

  static String get defaultQuality => _p.getString('quality') ?? 'best';
  static Future<void> setDefaultQuality(String q) => _p.setString('quality', q);
}

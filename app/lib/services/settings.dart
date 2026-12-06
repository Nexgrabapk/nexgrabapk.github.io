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
    final s = _p.getString('server') ?? AppConfig.defaultServer;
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

  static String get defaultQuality => _p.getString('quality') ?? 'best';
  static Future<void> setDefaultQuality(String q) => _p.setString('quality', q);
}

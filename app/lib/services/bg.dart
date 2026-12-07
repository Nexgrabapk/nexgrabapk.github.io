import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// Downloads ke dauran app background mein band na ho (notification).
class Bg {
  Bg._();
  static const _ch = MethodChannel('nexgrab/bg');
  static bool _running = false;
  static bool _asked = false;

  static Future<void> update(int active) async {
    if (!Platform.isAndroid) return;
    try {
      if (active > 0) {
        if (!_asked) {
          _asked = true;
          try {
            if ((await Permission.notification.status).isDenied) {
              await Permission.notification.request();
            }
          } catch (_) {}
        }
        await _ch.invokeMethod('start', {'text': '$active download chal rahe hain'});
        _running = true;
      } else if (_running) {
        await _ch.invokeMethod('stop');
        _running = false;
      }
    } catch (_) {}
  }
}

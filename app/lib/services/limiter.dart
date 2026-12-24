import 'dart:math';

/// Ek file ki raftaar ki had (us ke saare connections mil kar). bytes/second, 0 = koi had nahi.
class Throttle {
  int user = 0; // user ne khud lagayi (IDM ka "Speed Limiter")
  int fair = 0; // balancer ne lagayi
  final _clock = Stopwatch()..start();
  double _at = 0; // is waqt (ms) tak ka hissa kharch ho chuka

  int get limit => user > 0 && fair > 0 ? min(user, fair) : max(user, fair);

  /// [n] bytes aa gaye: had se zyada hon to utna ruko. Rukne se server bhi khud ahista ho jata hai (TCP).
  Future<void> take(int n, {bool Function()? stop}) async {
    var l = limit;
    if (l <= 0) return;
    final now = _clock.elapsedMilliseconds.toDouble();
    _at = max(_at, now - 100) + n * 1000 / l;
    var due = _at;
    while (true) {
      final left = due - _clock.elapsedMilliseconds;
      if (left <= 1 || (stop?.call() ?? false)) return;
      await Future.delayed(Duration(milliseconds: min(left, 250).ceil()));
      final x = limit;
      if (x <= 0) return _reset();
      if (x > l * 1.5) {
        // had barha di gayi: purana lamba intezar khatam
        due = _clock.elapsedMilliseconds + (due - _clock.elapsedMilliseconds) * l / x;
        _at = min(_at, due);
        l = x;
      }
    }
  }

  void _reset() => _at = 0;
}

class _Flow {
  double speed = 0;
  int slow = 0; // kitne second se apne hisse se neeche
  int free = 0; // itne second tak "khud hi ahista" maana jaye
  int age = 0;
}

/// Speed balancer: 3-4 files ek saath hon to net sab mein barabar. Koi file apne server ki wajah se ahista ho to us ka
/// bacha hua hissa doosron ko mil jata hai, is liye kul speed kam nahi hoti.
class Balancer {
  final _f = <String, _Flow>{};
  double _cap = 0; // net ki andazan poori raftaar
  double _g = 1.05; // had barabar hisse se kitni oopar: barabari ho to dheeli, na ho to sakht
  int _low = 0, _open = 0;

  /// Har second: id -> abhi ki raftaar. Wapas: id -> had (0 = koi nahi). [fixed]: jin par user ki apni had hai / jo rok nahi sakte.
  Map<String, int> tick(Map<String, int> now, {Set<String> fixed = const {}}) {
    final none = {for (final id in now.keys) id: 0};
    _f.removeWhere((id, _) => !now.containsKey(id));
    for (final e in now.entries) {
      final f = _f.putIfAbsent(e.key, _Flow.new);
      f.speed = f.age++ == 0 ? e.value.toDouble() : f.speed * 0.6 + e.value * 0.4;
    }
    final total = _f.values.fold<double>(0, (a, f) => a + f.speed);
    _cap = max(total, _cap * 0.99);
    if (_f.length < 2) {
      _cap = total;
      _g = 1.05;
      _low = _open = 0;
      return none;
    }
    // Hifazat: hadon ke sath kul speed gir gayi (ya net hi ahista ho gaya) - sab khol do aur naye sire se naapo
    if (_open > 0) {
      if (--_open == 0) _cap = total;
      return none;
    }
    _low = total < _cap * 0.7 ? _low + 1 : 0;
    if (_low >= 6) {
      _low = 0;
      _g = 1.05;
      _open = 5;
      return none;
    }

    final even = total / _f.length, full = total > _cap * 0.88;
    for (final f in _f.values) {
      if (f.speed > even) f.free = 0;
    }
    bool own(String id) => fixed.contains(id) || _f[id]!.free > 0;
    for (final e in _f.entries) {
      final f = e.value;
      if (own(e.key)) {
        if (f.free > 0) f.free--;
        f.slow = 0;
        continue;
      }
      // Net mein jagah hote hue bhi apna hissa na le saki: rukawat us ke server ki hai, us ka hissa doosron ko
      f.slow = f.speed < even * 0.8 && f.age > 6 && !full ? f.slow + 1 : max(0, f.slow - 1);
      if (f.slow >= 8) {
        f.slow = 0;
        f.free = 40;
      }
    }
    final mine = _f.keys.where((id) => !own(id)).toList();
    if (mine.isEmpty) return none;
    final used = _f.entries.where((e) => own(e.key)).fold<double>(0, (a, e) => a + e.value.speed);
    final share = max(max(65536.0, even), (_cap - used) / mine.length);
    final v = [for (final id in mine) _f[id]!.speed];
    final fair = v.reduce(min) > 0.85 * v.reduce(max);
    _g = !fair && full ? max(0.8, _g * 0.96) : min(fair ? 1.3 : 1.05, max(_g, 0.9) * 1.05);
    return {...none, for (final id in mine) id: (share * _g).round()};
  }
}

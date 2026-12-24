import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/services/limiter.dart';

/// Farzi net: kul [cap], har file ke connections ke hisab se hissa, server ki apni had
Map<String, int> net(double cap, Map<String, (int, double)> files, Map<String, int> lim) {
  final got = {for (final k in files.keys) k: 0.0};
  var left = cap;
  final open = files.keys.toSet();
  while (open.isNotEmpty && left > 1) {
    final w = open.fold<int>(0, (a, k) => a + files[k]!.$1);
    var used = 0.0;
    for (final k in open.toList()) {
      final top = min(files[k]!.$2, (lim[k] ?? 0) > 0 ? lim[k]!.toDouble() : double.infinity);
      final add = min(left * files[k]!.$1 / w, top - got[k]!);
      got[k] = got[k]! + add;
      used += add;
      if (got[k]! >= top - 1) open.remove(k);
    }
    left -= used;
    if (used < 1) break;
  }
  return {for (final e in got.entries) e.key: e.value.round()};
}

void main() {
  const mb = 1 << 20;
  test('balancer: 8, 1 aur 4 connections wali files barabar, kul speed kam nahi', () {
    final b = Balancer();
    final f = {'a': (8, double.infinity), 'b': (1, double.infinity), 'c': (4, double.infinity)};
    var lim = <String, int>{};
    final sum = {'a': 0.0, 'b': 0.0, 'c': 0.0};
    for (var i = 0; i < 140; i++) {
      final s = net(3.0 * mb, f, lim);
      lim = b.tick(s);
      if (i >= 40) s.forEach((k, v) => sum[k] = sum[k]! + v / 100 / mb); // 100 second ki ausat
    }
    for (final v in sum.values) {
      expect(v, closeTo(1, 0.2));
    }
    expect(sum.values.reduce((a, b) => a + b), greaterThan(2.85));
  });

  test('balancer: ahista server wali file ka bacha hissa doosron ko', () {
    final b = Balancer();
    final f = {'a': (8, double.infinity), 'b': (8, 0.1 * mb), 'c': (8, double.infinity)};
    var lim = <String, int>{}, sum = 0.0;
    for (var i = 0; i < 120; i++) {
      final s = net(3.0 * mb, f, lim);
      lim = b.tick(s);
      if (i >= 40) sum += s.values.reduce((a, b) => a + b);
    }
    expect(sum / 80 / mb, greaterThan(2.7));
  });

  test('balancer: speed upar neeche hoti rahe to bhi kisi file ko bhooka nahi rakhta', () {
    final r = Random(7), b = Balancer();
    final f = {'a': (8, double.infinity), 'b': (1, 0.25 * mb), 'c': (8, double.infinity)};
    var lim = <String, int>{};
    final sum = {'a': 0.0, 'b': 0.0, 'c': 0.0};
    for (var i = 0; i < 300; i++) {
      final s = net((2 + r.nextDouble() * 3) * mb, f, lim);
      lim = b.tick(s);
      if (i >= 50) s.forEach((k, v) => sum[k] = sum[k]! + v / 250 / mb);
    }
    expect(sum['a']! / sum['c']!, closeTo(1, 0.15));
    expect(sum.values.reduce((a, b) => a + b), greaterThan(3.5 * 0.88));
  });

  test('balancer: ek file akeli ho to koi had nahi; net tez ho jaye to speed barhti hai', () {
    final b = Balancer();
    expect(b.tick({'a': 5 * mb}), {'a': 0});
    final f = {'a': (8, double.infinity), 'c': (4, double.infinity)};
    var lim = <String, int>{}, s = <String, int>{};
    for (var i = 0; i < 90; i++) {
      s = net((i < 30 ? 1.0 : 6.0) * mb, f, lim);
      lim = b.tick(s);
    }
    expect(s.values.reduce((a, b) => a + b) / mb, greaterThan(5.5));
  });

  test('speed limiter: 8 connections mil kar bhi had ke andar, had hatate hi foran azaad', () async {
    final t = Throttle()..user = 400 * 1024;
    var got = 0;
    final w = Stopwatch()..start();
    Future<void> conn() async {
      while (w.elapsedMilliseconds < 2000) {
        got += 16384;
        await t.take(16384);
      }
    }

    await Future.wait([for (var i = 0; i < 8; i++) conn()]);
    expect(got / 1024 / (w.elapsedMilliseconds / 1000), inInclusiveRange(300, 520));
    t.user = 20 * 1024;
    final wait = t.take(20 * 1024 * 30); // 30 second ka intezar
    await Future.delayed(const Duration(milliseconds: 100));
    t.user = 0;
    await wait.timeout(const Duration(seconds: 1));
  });
}

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/services/seg_plan.dart';

void main() {
  // Har byte ek dafa aur sirf ek dafa aaye, file poori ho
  void checkCover(List<(int, int)> got, int total) {
    final seen = List<int>.filled(total, 0);
    for (final (a, b) in got) {
      for (var i = a; i <= b; i++) {
        seen[i]++;
      }
    }
    expect(seen.every((c) => c == 1), isTrue, reason: 'koi byte reh gaya ya do dafa aaya');
  }

  test('slow hissa aadha kar ke doosre connections le lete hain, file poori aur bina dohraye', () async {
    const total = 4000, chunk = 25;
    final plan = SegPlan.fresh(total, 4, chunk, (i) => 'p$i');
    final got = <(int, int)>[];
    await plan.run(4, (s, from, to) async {
      // pehla hissa bahut slow, baqi tez
      await Future.delayed(Duration(milliseconds: s.file == 'p0' ? 20 : 1));
      got.add((from, to));
      s.have += to - from + 1;
    });
    expect(plan.complete, isTrue);
    checkCover(got, total);
    expect(plan.segs.length, greaterThan(4), reason: 'slow hissa kata jana chahiye tha');
    expect(plan.received, total);
  });

  test('beech mein toote (aadha aaye) to wahin se aage, kuch dobara nahi', () async {
    const total = 1000, chunk = 40;
    final plan = SegPlan.fresh(total, 3, chunk, (i) => 'p$i');
    final got = <(int, int)>[];
    var broke = 0;
    final rnd = Random(7);
    await plan.run(3, (s, from, to) async {
      await Future.delayed(const Duration(milliseconds: 1));
      if (rnd.nextInt(4) == 0 && broke < 15) {
        broke++;
        final half = (to - from + 1) ~/ 2;
        if (half > 0) {
          got.add((from, from + half - 1));
          s.have += half;
        }
        return; // jaise Downloads: toota, jitna aaya jora, phir agli koshish
      }
      got.add((from, to));
      s.have += to - from + 1;
    });
    expect(plan.complete, isTrue);
    checkCover(got, total);
  });

  test('resume: naqsha save/load, pehle wala data rakha jata hai', () async {
    const total = 900, chunk = 30;
    final plan = SegPlan.fresh(total, 3, chunk, (i) => 'p$i');
    final got = <(int, int)>[];
    var calls = 0;
    try {
      await plan.run(3, (s, from, to) async {
        await Future.delayed(const Duration(milliseconds: 1));
        if (++calls > 12) throw Exception('net gaya');
        got.add((from, to));
        s.have += to - from + 1;
      });
    } catch (_) {}
    final sizes = {for (final s in plan.segs) s.file: s.have};
    final again = SegPlan.fromJson(plan.toJson(), total, chunk, (i) => 'p$i', (f) => sizes[f] ?? 0)!;
    expect(again.received, plan.received);
    await again.run(3, (s, from, to) async {
      await Future.delayed(const Duration(milliseconds: 1));
      got.add((from, to));
      s.have += to - from + 1;
    });
    expect(again.complete, isTrue);
    checkCover(got, total);
    expect(SegPlan.fromJson(plan.toJson(), total + 1, chunk, (i) => 'p$i', (f) => 0), isNull);
  });

  test('server ek connection roke (403) to baqi connections us ka hissa utha lete hain', () async {
    const total = 2000, chunk = 25;
    final plan = SegPlan.fresh(total, 4, chunk, (i) => 'p$i');
    final got = <(int, int)>[];
    var drops = 0;
    await plan.run(4, (s, from, to) async {
      await Future.delayed(const Duration(milliseconds: 1));
      // pehle do connections ko server rok deta hai
      if (drops < 2 && (s.file == 'p0' || s.file == 'p1')) {
        drops++;
        throw SegDrop('403');
      }
      got.add((from, to));
      s.have += to - from + 1;
    }, rest: (_, __) => const Duration(milliseconds: 3));
    expect(plan.complete, isTrue);
    checkCover(got, total);
  });

  test('sab connections ruk jayein to SegStalled, aaya hua data mehfooz', () async {
    const total = 1000, chunk = 20;
    final plan = SegPlan.fresh(total, 3, chunk, (i) => 'p$i');
    var n = 0;
    await expectLater(
      plan.run(3, (s, from, to) async {
        await Future.delayed(const Duration(milliseconds: 1));
        if (++n > 9) throw SegDrop('403');
        s.have += to - from + 1;
      }, rest: (_, __) => const Duration(milliseconds: 1)),
      throwsA(isA<SegStalled>()),
    );
    expect(plan.received, greaterThan(0));
    expect(plan.complete, isFalse);
  });

  test('ramp: ek connection se shuru, 3 ki had wale server par baar baar nahi khatkhatata', () async {
    final p = SegPlan.fresh(4000, 8, 10, (i) => 'r$i', span: 0);
    var now = 0, most = 0, refused = 0, first = -1;
    await p.run(8, (s, a, b) async {
      if (first < 0) first = now;
      if (now >= 3) {
        refused++;
        throw SegDrop('403');
      }
      now++;
      most = most < now ? now : most;
      while (s.next <= s.end) {
        await Future.delayed(const Duration(milliseconds: 1));
        s.have += 5;
      }
      now--;
    }, ramp: const Duration(milliseconds: 15), rest: (_, __) => const Duration(minutes: 5));
    expect(p.complete, true);
    expect(most, 3);
    expect(refused, 1);
  });

  test('ek do dafa rukna (Tor) poori download ko 1 connection par nahi atkata: phir 8 tak', () async {
    final p = SegPlan.fresh(80000, 8, 10, (i) => 'r$i', span: 0);
    var now = 0, most = 0, no = 0, asked = 0;
    await p.run(8, (s, a, b) async {
      asked++;
      if (now > 0 && (asked == 2 || asked == 3 || asked == 6)) {
        no++;
        throw SegDrop('reset');
      }
      now++;
      most = max(most, now);
      while (s.next <= s.end) {
        await Future.delayed(const Duration(milliseconds: 1));
        s.have += 20;
      }
      now--;
    }, ramp: const Duration(milliseconds: 5), rest: (k, _) => Duration(milliseconds: 10 * k));
    expect(p.complete, true);
    expect(no, 3);
    expect(most, 8);
  });

  test('sakht server: kisi bhi 60 second mein 5 se zyada dafa nahi khatkhatate', () {
    final at = <int>[0];
    for (var k = 1; k < 12; k++) {
      at.add(at.last + SegPlan.knock(k).inSeconds);
    }
    for (final a in at) {
      expect(at.where((x) => x >= a && x < a + 60).length, lessThanOrEqualTo(5));
    }
  });
}

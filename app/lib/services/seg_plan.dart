import 'dart:async';
import 'dart:convert';
import 'dart:math';

/// Ye connection is hisse ko chhor de (server ne is connection ko roka, jaise 403) - baqi connections utha lenge
class SegDrop implements Exception {
  final Object cause;
  SegDrop(this.cause);
  @override
  String toString() => '$cause';
}

/// Sab connections ko server ne rok diya aur file adhoori reh gayi
class SegStalled implements Exception {
  final Object? cause;
  SegStalled(this.cause);
  @override
  String toString() => '${cause ?? 'File adhoori reh gayi'}';
}

/// Ek hissa: file ke [start]..[end] bytes. [have] = jitne aa chuke (shuru se lagatar).
class Seg {
  int start;
  int end;
  int have;
  final String file;
  bool busy = false; // koi worker is par laga hai
  int inflightTo = -1; // chalti request kahan tak mangi gayi hai

  Seg(this.start, this.end, this.file, {this.have = 0});

  int get size => end - start + 1;
  int get next => start + have; // agla byte jo chahiye
  bool get done => next > end;

  Map<String, dynamic> toJson() => {'s': start, 'e': end, 'f': file, 'h': have};
}

/// IDM jaisa intezam: N connections. Jo hissa jaldi khatam ho, us ka connection sab se bare bache hue hisse ko
/// aadha kar ke us ka doosra aadha utha leta hai. Is tarah aakhir tak saare connections chalte rehte hain;
/// pehle tez hisse khatam hote hi connections kam ho kar speed gir jati thi.
class SegPlan {
  final int total;
  final int chunk;
  final List<Seg> segs;
  final String Function(int index) fileFor;
  int _nextIndex;

  SegPlan._(this.total, this.chunk, this.segs, this.fileFor, this._nextIndex);

  factory SegPlan.fresh(int total, int n, int chunk, String Function(int index) fileFor) {
    final size = (total / n).ceil();
    final segs = <Seg>[];
    for (var i = 0; i < n; i++) {
      final s = i * size;
      if (s >= total) break;
      segs.add(Seg(s, min(total - 1, s + size - 1), fileFor(i)));
    }
    return SegPlan._(total, chunk, segs, fileFor, segs.length);
  }

  /// Pichli dafa ka naqsha (resume). [haveOf] = har part file ka maujooda size.
  static SegPlan? fromJson(String raw, int total, int chunk, String Function(int index) fileFor, int Function(String file) haveOf) {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (j['t'] != total) return null;
      final segs = <Seg>[];
      for (final m in (j['p'] as List).cast<Map>()) {
        final s = Seg(m['s'] as int, m['e'] as int, m['f'] as String);
        s.have = min((m['h'] as int?) ?? haveOf(s.file), s.size);
        segs.add(s);
      }
      if (!_covers(segs, total)) return null;
      return SegPlan._(total, chunk, segs, fileFor, (j['n'] as int?) ?? segs.length);
    } catch (_) {
      return null;
    }
  }

  String toJson() => jsonEncode({'t': total, 'n': _nextIndex, 'p': [for (final s in segs) s.toJson()]});

  static bool _covers(List<Seg> segs, int total) {
    final l = [...segs]..sort((a, b) => a.start.compareTo(b.start));
    var at = 0;
    for (final s in l) {
      if (s.start != at || s.end < s.start) return false;
      at = s.end + 1;
    }
    return at == total;
  }

  int get received => segs.fold(0, (a, s) => a + min(s.have, s.size));
  bool get complete => segs.every((s) => s.done);
  List<Seg> get ordered => [...segs]..sort((a, b) => a.start.compareTo(b.start));

  /// Agla tukra jo [s] ke liye mangna hai, ya null (hissa poora).
  (int, int)? nextRange(Seg s) {
    if (s.done) return null;
    final from = s.next;
    final to = min(s.end, from + chunk - 1);
    s.inflightTo = to;
    return (from, to);
  }

  /// Khaali worker ke liye kaam: pehle koi adhoora hissa jis par koi na laga ho, warna sab se bara bacha hua
  /// hissa aadha kar ke us ka doosra aadha. Kaam na ho to null.
  Seg? take() {
    for (final s in segs) {
      if (!s.busy && !s.done) {
        s.busy = true;
        return s;
      }
    }
    Seg? best;
    var bestLeft = 0;
    for (final s in segs) {
      if (!s.busy || s.done) continue;
      final from = max(s.next, s.inflightTo + 1); // jo abhi mangwaya ja raha hai us se aage
      final left = s.end - from + 1;
      if (left > bestLeft) {
        best = s;
        bestLeft = left;
      }
    }
    // Chhote bache hisse ko kaatne ka faida nahi (do tukron se kam)
    if (best == null || bestLeft < 2 * chunk) return null;
    final from = max(best.next, best.inflightTo + 1);
    final mid = from + bestLeft ~/ 2;
    final n = Seg(mid, best.end, fileFor(_nextIndex++));
    best.end = mid - 1;
    n.busy = true;
    segs.add(n);
    return n;
  }

  /// [workers] connections chalao. [fetch] tukra (from..to) laye aur `s.have` barhaye.
  /// Server kisi connection ko roke ([SegDrop]) to wo connection [rest] jitna aaram kar ke WAPAS aata hai - pehle
  /// hamesha ke liye band ho jata tha aur speed girti jati thi. Lagatar itni rukawatein ke koi bhi na chale: [SegStalled].
  Future<void> run(int workers, Future<void> Function(Seg s, int from, int to) fetch,
      {void Function()? onChange, Duration Function(int n)? rest}) async {
    final n = max(1, workers);
    final wait = rest ?? (int k) => Duration(seconds: 20 * min(k, 3));
    Object? err;
    StackTrace? st;
    Object? dropped;
    var drops = 0; // lagatar rukawatein (koi bhi data aaye to zero)
    final over = Completer<void>();
    void finish() {
      if (!over.isCompleted) over.complete();
    }

    Future<void> worker() async {
      var mine = 0;
      while (err == null && drops < 2 * n) {
        final s = take();
        if (s == null) return;
        onChange?.call();
        while (err == null) {
          final r = nextRange(s);
          if (r == null) break;
          final had = s.have;
          try {
            await fetch(s, r.$1, r.$2);
            if (s.have > had) drops = mine = 0;
          } on SegDrop catch (e) {
            if (s.have > had) drops = mine = 0;
            dropped = e.cause;
            drops++;
            mine++;
            break;
          } catch (e, t) {
            err ??= e;
            st ??= t;
            break;
          }
        }
        s.busy = false;
        onChange?.call();
        if (complete || err != null || drops >= 2 * n) {
          finish();
          return;
        }
        if (mine > 0) await Future.any([Future<void>.delayed(wait(mine)), over.future]);
      }
    }

    await Future.wait(List.generate(n, (_) => worker()));
    if (err != null) Error.throwWithStackTrace(err!, st ?? StackTrace.current);
    if (!complete) throw SegStalled(dropped);
  }
}

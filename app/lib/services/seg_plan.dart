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

  /// Ek request mein kitna maangna hai. 0 = poora hissa ek hi request mein (IDM jaisa: server par kam requests,
  /// warna GBs ki file par sau se zyada requests jati thin aur server rok deta tha)
  final int span;
  final List<Seg> segs;
  final String Function(int index) fileFor;
  int _nextIndex;

  SegPlan._(this.total, this.chunk, this.span, this.segs, this.fileFor, this._nextIndex);

  factory SegPlan.fresh(int total, int n, int chunk, String Function(int index) fileFor, {int? span}) {
    final size = (total / n).ceil();
    final segs = <Seg>[];
    for (var i = 0; i < n; i++) {
      final s = i * size;
      if (s >= total) break;
      segs.add(Seg(s, min(total - 1, s + size - 1), fileFor(i)));
    }
    return SegPlan._(total, chunk, span ?? chunk, segs, fileFor, segs.length);
  }

  /// Pichli dafa ka naqsha (resume). [haveOf] = har part file ka maujooda size.
  static SegPlan? fromJson(String raw, int total, int chunk, String Function(int index) fileFor, int Function(String file) haveOf, {int? span}) {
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
      return SegPlan._(total, chunk, span ?? chunk, segs, fileFor, (j['n'] as int?) ?? segs.length);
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
    final to = span > 0 ? min(s.end, from + span - 1) : s.end;
    s.inflightTo = to;
    return (from, to);
  }

  /// Hissa kahan se aage kaata ja sakta hai. Poora hissa ek request mein ho to abhi ki jagah se aage (fetch khud
  /// naye aakhir par ruk jata hai), warna mangwaye hue tukre se aage.
  int _cutFrom(Seg s) => span > 0 ? max(s.next, s.inflightTo + 1) : s.next;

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
      final from = _cutFrom(s);
      final left = s.end - from + 1;
      if (left > bestLeft) {
        best = s;
        bestLeft = left;
      }
    }
    // Chhote bache hisse ko kaatne ka faida nahi (do tukron se kam)
    if (best == null || bestLeft < 2 * chunk) return null;
    final from = _cutFrom(best);
    final mid = from + bestLeft ~/ 2;
    final n = Seg(mid, best.end, fileFor(_nextIndex++));
    best.end = mid - 1;
    n.busy = true;
    segs.add(n);
    return n;
  }

  /// [workers] tak connections chalao. [fetch] tukra (from..to) laye aur `s.have` barhaye.
  ///
  /// Server connection roke ([SegDrop]):
  ///  - doosre connections chal rahe hon to utne par hi raazi raho, aur [rest] (all: false) ke baad sirf EK aur aazmao
  ///  - koi bhi na chal raha ho to sab ruk jao, [rest] (all: true) ke baad sirf EK connection se dobara
  /// Server ko baar baar khatkhatane se wo poora IP rok deta hai. [quiet] dafa lagatar kuch na mile: [SegStalled].
  Future<void> run(int workers, Future<void> Function(Seg s, int from, int to) fetch,
      {void Function()? onChange,
      Duration Function(int n, bool all)? rest,
      int quiet = 6,
      Duration? ramp,
      void Function()? abort,
      Future<Object>? stop}) {
    final n = max(1, workers);
    final wait = rest ??
        (int k, bool all) => all
            ? Duration(seconds: const [20, 45, 90, 180, 300][min(k, 5) - 1])
            : Duration(seconds: min(600, 90 * (1 << min(k - 1, 3))));
    final out = Completer<void>();
    // [ramp]: ek connection se shuru, data aata rahe to har [ramp] baad ek aur. Sab ek saath maangne par sakht
    // server poora IP rok dete hain; is tarah jahan server roke wahin ruk jate hain.
    var allowed = ramp == null ? n : 1, active = 0, silent = 0, refused = 0;
    var mark = received; // pichli poori rukawat par kitna aa chuka tha
    var closing = false, resting = false;
    Object? err, dropped;
    StackTrace? st;
    Timer? timer, grow;

    void end() {
      if (active > 0 || out.isCompleted) return;
      timer?.cancel();
      grow?.cancel();
      if (err != null) {
        out.completeError(err!, st);
      } else if (complete) {
        out.complete();
      } else {
        out.completeError(SegStalled(dropped));
      }
    }

    void close([Object? e, StackTrace? t]) {
      if (!closing) {
        closing = true;
        err = e;
        st = t;
        timer?.cancel();
        if (e != null) abort?.call();
      }
      end();
    }

    late void Function() pump;

    void raise() {
      allowed = min(n, allowed + 1);
    }

    void later(Duration d, void Function() f) {
      timer?.cancel();
      timer = Timer(d, () {
        timer = null;
        if (closing) return;
        f();
        pump();
        // Ek connection chal para: thori der baad ek aur aazmao (wo bhi ruka to ye timer badal jata hai)
        if (timer == null && allowed < n) later(wait(max(1, refused), false), raise);
      });
    }

    Future<void> serve(Seg s) async {
      try {
        while (!closing) {
          final r = nextRange(s);
          if (r == null) break;
          await fetch(s, r.$1, r.$2);
        }
        s.busy = false;
        active--;
      } on SegDrop catch (e) {
        s.busy = false;
        active--;
        dropped = e.cause;
        grow?.cancel(); // server ki had mil gayi
        if (active > 0) {
          allowed = active;
          refused++;
          if (!closing) later(wait(refused, false), raise);
        } else if (!closing) {
          silent = received > mark ? 1 : silent + 1;
          mark = received;
          if (silent > quiet) return close();
          allowed = 1;
          resting = true;
          later(wait(silent, true), () => resting = false);
        }
      } catch (e, t) {
        s.busy = false;
        active--;
        return close(e, t);
      }
      onChange?.call();
      if (complete || closing) return close();
      pump();
    }

    pump = () {
      if (closing || resting) return; // resting: sab ruke hue hain, aaram ka waqt
      while (active < allowed) {
        final s = take();
        if (s == null) break;
        active++;
        serve(s);
        onChange?.call();
      }
    };

    stop?.then((e) => close(e, StackTrace.current));
    if (complete) {
      out.complete();
    } else {
      pump();
      if (ramp != null && n > 1) {
        var seen = received;
        grow = Timer.periodic(ramp, (t) {
          if (closing || allowed >= n) return t.cancel();
          if (received <= seen) return; // abhi data shuru nahi hua
          seen = received;
          raise();
          pump();
        });
      }
    }
    return out.future;
  }
}

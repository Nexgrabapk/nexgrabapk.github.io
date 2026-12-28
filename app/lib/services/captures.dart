import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// YouTube, IDM jaisa (PC): Chrome mein chalti video ka data extension bhejti hai, yahan do files mein jama hota hai
/// (tasveer .v, awaz .a). YouTube se app alag se kuch nahi poochti.
class Capture {
  Capture(this.id, this.base);
  final String id, base;
  static final all = <String, Capture>{};

  final _done = Completer<void>();
  Future<void> get done => _done.future;
  DateTime last = DateTime.now();
  bool hello = false, stop = false;
  double p = 0;
  int got = 0;
  void Function()? onMove;
  final _f = <String, RandomAccessFile>{};

  File file(String k) => File('$base.$k.nxcap');

  static Capture open(String id, String base) => all[id] = Capture(id, base);

  Future<void> data(String k, String b64, bool reset) async {
    if (stop || (k != 'v' && k != 'a')) return;
    last = DateTime.now();
    if (reset) {
      // Player ne video naye sire se shuru ki (quality set karne ke liye)
      for (final f in _f.values) {
        await f.truncate(0);
        await f.setPosition(0);
      }
      got = 0;
    }
    final b = base64Decode(b64);
    final f = _f[k] ??= await file(k).open(mode: FileMode.write);
    await f.writeFrom(b);
    got += b.length;
    onMove?.call();
  }

  void stat(double x, {bool end = false, String err = ''}) {
    last = DateTime.now();
    if (x > p) p = x;
    onMove?.call();
    if (_done.isCompleted) return;
    if (err.isNotEmpty) _done.completeError(Exception(err));
    if (end) _done.complete();
  }

  void fail(Object e) {
    stop = true;
    if (!_done.isCompleted) _done.completeError(e);
  }

  Future<void> close() async {
    stop = true;
    for (final f in _f.values) {
      try {
        await f.close();
      } catch (_) {}
    }
    _f.clear();
  }

  Future<void> clean() async {
    await close();
    for (final k in ['v', 'a']) {
      try {
        await file(k).delete();
      } catch (_) {}
    }
    all.remove(id);
  }

  /// WebM (Opus) awaz ko AAC banana parta hai, AAC seedhi MP4 mein jati hai
  Future<bool> webm(String k) async {
    final f = await file(k).open();
    final b = await f.read(2);
    await f.close();
    return b.length == 2 && b[0] == 0x1a && b[1] == 0x45;
  }
}

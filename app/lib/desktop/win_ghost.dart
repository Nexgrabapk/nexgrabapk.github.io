import 'dart:async';
import 'dart:ffi';
import 'dart:io';

/// YouTube wali chhoti Chrome window ko nazar se hatao: shaffaf, taskbar mein nahi, mouse us ke aar paar.
/// Minimize / hide jaan boojh kar nahi: chhupi window mein Chrome video rok ya sust kar deta hai.
class WinGhost {
  WinGhost._();
  static final _u = DynamicLibrary.open('user32.dll');
  static final _ole = DynamicLibrary.open('ole32.dll');
  static final _alloc = _ole.lookupFunction<Pointer<Void> Function(Size), Pointer<Void> Function(int)>('CoTaskMemAlloc');
  static final _find = _u.lookupFunction<IntPtr Function(IntPtr, IntPtr, Pointer<Uint16>, Pointer<Uint16>),
      int Function(int, int, Pointer<Uint16>, Pointer<Uint16>)>('FindWindowExW');
  static final _visible = _u.lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsWindowVisible');
  static final _alive = _u.lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsWindow');
  static final _text = _u.lookupFunction<Int32 Function(IntPtr, Pointer<Uint16>, Int32), int Function(int, Pointer<Uint16>, int)>('GetWindowTextW');
  static final _rect = _u.lookupFunction<Int32 Function(IntPtr, Pointer<Int32>), int Function(int, Pointer<Int32>)>('GetWindowRect');
  static final _dpi = _u.lookupFunction<Uint32 Function(IntPtr), int Function(int)>('GetDpiForWindow');
  static final _get = _u.lookupFunction<IntPtr Function(IntPtr, Int32), int Function(int, int)>('GetWindowLongPtrW');
  static final _set = _u.lookupFunction<IntPtr Function(IntPtr, Int32, IntPtr), int Function(int, int, int)>('SetWindowLongPtrW');
  static final _alpha = _u.lookupFunction<Int32 Function(IntPtr, Uint32, Uint8, Uint32), int Function(int, int, int, int)>('SetLayeredWindowAttributes');
  static final _pos = _u.lookupFunction<Int32 Function(IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32),
      int Function(int, int, int, int, int, int, int)>('SetWindowPos');
  static final _show = _u.lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>('ShowWindow');
  static final _post = _u.lookupFunction<Int32 Function(IntPtr, Uint32, IntPtr, IntPtr), int Function(int, int, int, int)>('PostMessageW');

  static final Pointer<Uint16> _cls = () {
    const s = 'Chrome_WidgetWin_1'; // Chrome aur Edge dono
    final p = _alloc(s.length * 2 + 2).cast<Uint16>();
    p.asTypedList(s.length + 1)
      ..setAll(0, s.codeUnits)
      ..[s.length] = 0;
    return p;
  }();
  static final _buf = _alloc(512).cast<Uint16>();
  static final _r = _alloc(16).cast<Int32>();

  static const _layered = 0x80000, _through = 0x20, _tool = 0x80, _app = 0x40000, _noAct = 0x8000000;
  static final _mine = <String, int>{}; // capture id -> window

  static List<int> _windows() {
    final out = <int>[];
    var h = 0;
    while (out.length < 500 && (h = _find(0, h, _cls, nullptr)) != 0) {
      out.add(h);
    }
    return out;
  }

  static String _title(int h) => String.fromCharCodes(_buf.asTypedList(_text(h, _buf, 256)));

  static bool _small(int h) {
    if (_rect(h, _r) == 0) return false;
    final k = _dpi(h) / 96, w = (_r[2] - _r[0]) / k, t = (_r[3] - _r[1]) / k;
    return w > 100 && w < 560 && t > 100 && t < 460;
  }

  /// Is capture ki window ab khulne wali hai: aate hi ghayab karo. Pehchan: nayi + chhoti,
  /// phir extension ka likha title "NexGrab <id>". Title na aaye to wo hamari nahi, wapas dikha do.
  static void watch(String id) {
    if (!Platform.isWindows || _mine.containsKey(id)) return;
    try {
      final old = _windows().toSet(), t = Stopwatch()..start(), name = 'NexGrab $id';
      int? h;
      Timer.periodic(const Duration(milliseconds: 15), (x) {
        try {
          if (h != null && _alive(h!) == 0) h = null;
          if (h == null) {
            for (final w in _windows()) {
              if (old.contains(w) || _mine.containsValue(w) || _visible(w) == 0 || !_small(w)) continue;
              h = w;
              _ghost(w, true);
              break;
            }
          }
          final sure = h != null && _title(h!).startsWith(name);
          if (sure) _mine[id] = h!;
          if (sure || t.elapsed.inSeconds >= 25) {
            x.cancel();
            if (!sure && h != null) _ghost(h!, false);
          }
        } catch (_) {
          x.cancel();
        }
      });
    } catch (_) {}
  }

  static void _ghost(int h, bool on) {
    final ex = _get(h, -20);
    if (on) {
      _set(h, -20, ex | _layered);
      _alpha(h, 0, 0, 2);
      // Taskbar style sirf chhupa kar dobara dikhane par manta hai
      _show(h, 0);
      _set(h, -20, (ex | _layered | _through | _tool | _noAct) & ~_app);
      _alpha(h, 0, 0, 2);
      _show(h, 8); // SW_SHOWNA: focus nahi leti
      _pos(h, -1, 0, 0, 0, 0, 0x13); // sab se upar (warna Chrome use "dhaki hui" samajh kar rok deta hai), magar shaffaf
    } else {
      _show(h, 0);
      _set(h, -20, ex & ~(_layered | _through | _tool | _noAct));
      _pos(h, -2, 0, 0, 0, 0, 0x13);
      _show(h, 8);
    }
  }

  static int? of(String id) => _mine[id];

  /// Kaam khatam: extension window khud band karti hai; na kar sake to shaffaf window pari na rahe
  static void done(String id) {
    final h = _mine[id];
    if (h == null) return;
    Timer(const Duration(seconds: 6), () {
      _mine.remove(id);
      try {
        if (_alive(h) != 0 && _title(h).startsWith('NexGrab $id')) _post(h, 0x10, 0, 0);
      } catch (_) {}
    });
  }
}

import 'dart:ffi';
import 'dart:io';

final class _Sei extends Struct {
  @Uint32()
  external int cb;
  @Uint32()
  external int mask;
  @IntPtr()
  external int hwnd;
  external Pointer<Uint16> verb, file, params, dir;
  @Int32()
  external int show;
  @IntPtr()
  external int inst;
  external Pointer<Void> idList;
  external Pointer<Uint16> cls;
  @IntPtr()
  external int key;
  @Uint32()
  external int hot;
  @IntPtr()
  external int icon;
  @IntPtr()
  external int proc;
}

/// Windows ko seedha bolo: file us ki default app mein kholo / Explorer mein file chun kar dikhao.
/// (explorer.exe ko command se dene par "/" ya "," wale path par Documents khul jata tha.)
class WinOpen {
  WinOpen._();
  static final _ole = DynamicLibrary.open('ole32.dll');
  static final _shell = DynamicLibrary.open('shell32.dll');
  static final _alloc = _ole.lookupFunction<Pointer<Void> Function(Size), Pointer<Void> Function(int)>('CoTaskMemAlloc');
  static final _free = _ole.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('CoTaskMemFree');
  static final _init = _ole.lookupFunction<Int32 Function(Pointer<Void>, Uint32), int Function(Pointer<Void>, int)>('CoInitializeEx');
  static final _exec = _shell.lookupFunction<Int32 Function(Pointer<_Sei>), int Function(Pointer<_Sei>)>('ShellExecuteExW');
  static final _pidl = _shell.lookupFunction<Pointer<Void> Function(Pointer<Uint16>), Pointer<Void> Function(Pointer<Uint16>)>('ILCreateFromPathW');
  static final _show = _shell.lookupFunction<Int32 Function(Pointer<Void>, Uint32, Pointer<Void>, Uint32), int Function(Pointer<Void>, int, Pointer<Void>, int)>(
      'SHOpenFolderAndSelectItems');
  static final _assoc = DynamicLibrary.open('shlwapi.dll').lookupFunction<
      Int32 Function(Uint32, Uint32, Pointer<Uint16>, Pointer<Uint16>, Pointer<Uint16>, Pointer<Uint32>),
      int Function(int, int, Pointer<Uint16>, Pointer<Uint16>, Pointer<Uint16>, Pointer<Uint32>)>('AssocQueryStringW');

  /// Windows ka apna path: sirf "\"
  static String fix(String p) => p.replaceAll('/', r'\');

  static Pointer<Uint16> _w(String s) {
    final u = s.codeUnits, p = _alloc(u.length * 2 + 2).cast<Uint16>();
    p.asTypedList(u.length + 1)
      ..setAll(0, u)
      ..[u.length] = 0;
    return p;
  }

  /// > 32 = khul gayi, warna Windows ka SE_ERR number
  static int _run(String path, String? verb) {
    _init(nullptr, 2);
    final f = _w(path), d = _w(File(path).parent.path), v = verb == null ? nullptr.cast<Uint16>() : _w(verb);
    final n = sizeOf<_Sei>(), e = _alloc(n).cast<_Sei>();
    e.cast<Uint8>().asTypedList(n).fillRange(0, n, 0);
    e.ref
      ..cb = n
      ..mask = 0x100 | 0x400 // NOASYNC (window foran band ho to bhi khule), Windows ka apna error dabba nahi
      ..verb = v
      ..file = f
      ..dir = d
      ..show = 1;
    final ok = _exec(e) != 0, r = e.ref.inst;
    for (final p in [f, d, v, e]) {
      if (p != nullptr) _free(p.cast());
    }
    return ok ? 33 : r;
  }

  static const _gone = 'File nahi mili (delete ho gayi ya jagah badal di gayi)';

  /// Default app mein (PDF: Chrome / Edge, ZIP / RAR: WinRAR...). Koi app na lagi ho to Windows khud poochta hai. null = theek
  static String? open(String path) {
    final p = fix(path);
    if (FileSystemEntity.typeSync(p) == FileSystemEntityType.notFound) return _gone;
    final r = _run(p, null);
    if (r > 32 || r == 5) return null; // 5: user ne khud "No" dabaya
    return r == 31 || r == 27 ? openWith(p) : 'Windows is file ko nahi khol saka ($r)';
  }

  /// "Is file ko kis app se kholna hai?"
  static String? openWith(String path) {
    final p = fix(path);
    if (!File(p).existsSync()) return _gone;
    if (_run(p, 'openas') <= 32) Process.start('rundll32.exe', ['shell32.dll,OpenAs_RunDLL', p]).ignore();
    return null;
  }

  /// Sahi folder kholo aur file chuni hui dikhao
  static String? reveal(String path) {
    final p = fix(path);
    if (File(p).existsSync()) {
      _init(nullptr, 2);
      final w = _w(p), id = _pidl(w);
      _free(w.cast());
      final ok = id != nullptr && _show(id, 0, nullptr, 0) >= 0;
      if (id != nullptr) _free(id);
      if (ok) return null;
    }
    final dir = Directory(p).existsSync() ? p : File(p).parent.path;
    if (!Directory(dir).existsSync()) return _gone;
    return _run(dir, null) > 32 ? null : 'Folder nahi khul saka';
  }

  /// Is type ki default app ka naam ("Google Chrome"). Khaali = koi nahi lagi
  static String appFor(String path) {
    try {
      final n = path.split(RegExp(r'[\\/]')).last, dot = n.lastIndexOf('.');
      if (dot < 0) return '';
      final x = _w(n.substring(dot)), len = _alloc(4).cast<Uint32>()..value = 260, out = _alloc(520).cast<Uint16>();
      final r = _assoc(0x400, 4, x, nullptr, out, len); // 0x400: "Open with" ko app na ginno
      final s = r == 0 && len.value > 1 ? String.fromCharCodes(out.asTypedList(len.value - 1)) : '';
      for (final p in [x, len, out]) {
        _free(p.cast());
      }
      return s;
    } catch (_) {
      return '';
    }
  }
}

import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

typedef _OpenC = Int32 Function(Pointer<Uint8>, Int32, VarArgs<(Uint32,)>);
typedef _WriteC = IntPtr Function(Int32, Pointer<Uint8>, Size, Int64);
typedef _TruncC = Int32 Function(Int32, Int64);

/// Kahin bhi likhne wali file, 2 GB se bari bhi.
/// Dart ka apna File.open(append) Android par 32-bit lseek istemal karta hai: 32-bit app mein 2 GB se bari file
/// "Cannot open file (Success, errno 0)" de kar khulti hi nahi, aur truncate 4 GB par ghoom jata hai.
/// Is liye Android / Linux par seedha libc ke 64-bit functions.
class BigFile {
  final int _fd;
  final RandomAccessFile? _raf;
  final String path;
  BigFile._(this.path, this._fd, this._raf);

  static bool get _native => Platform.isAndroid || Platform.isLinux;
  static final _c = DynamicLibrary.open(Platform.isAndroid ? 'libc.so' : 'libc.so.6');
  static final _malloc = _c.lookupFunction<Pointer<Uint8> Function(Size), Pointer<Uint8> Function(int)>('malloc');
  static final _free = _c.lookupFunction<Void Function(Pointer<Uint8>), void Function(Pointer<Uint8>)>('free');
  static final _open = _c.lookupFunction<_OpenC, int Function(Pointer<Uint8>, int, int)>('open64');
  static final _write = _c.lookupFunction<_WriteC, int Function(int, Pointer<Uint8>, int, int)>('pwrite64');
  static final _trunc = _c.lookupFunction<_TruncC, int Function(int, int)>('ftruncate64');
  static final _close = _c.lookupFunction<Int32 Function(Int32), int Function(int)>('close');
  static final _errno = _c.lookupFunction<Pointer<Int32> Function(), Pointer<Int32> Function()>(
      Platform.isAndroid ? '__errno' : '__errno_location');

  FileSystemException _err(String what, int code) => FileSystemException(what, path, OSError('', code));

  static Future<BigFile> open(String path) async {
    if (!_native) return BigFile._(path, -1, await File(path).open(mode: FileMode.append));
    final b = SystemEncoding().encode(path);
    final p = _malloc(b.length + 1);
    p.asTypedList(b.length + 1)
      ..setAll(0, b)
      ..[b.length] = 0;
    final fd = _open(p, 0x1 | 0x40 | 0x80000, 0x1b0); // O_WRONLY | O_CREAT | O_CLOEXEC, 0660
    final e = fd < 0 ? _errno().value : 0;
    _free(p);
    final f = BigFile._(path, fd, null);
    if (fd < 0) throw f._err('file nahi khuli', e);
    return f;
  }

  Future<void> truncate(int size) async {
    if (_raf != null) {
      await _raf.truncate(size);
      return;
    }
    if (_trunc(_fd, size) != 0) throw _err('file ka size nahi bana', _errno().value);
  }

  /// Poora [b] is jagah [at] par. Likhai alag isolate mein: phone ki storage atke to screen na jame.
  Future<void> write(Uint8List b, int at) async {
    if (b.isEmpty) return;
    if (_raf != null) {
      await _raf.setPosition(at);
      await _raf.writeFrom(b);
      return;
    }
    final p = _malloc(b.length);
    if (p == nullptr) throw _err('memory kam hai', 12);
    try {
      p.asTypedList(b.length).setAll(0, b);
      final e = await _put(_fd, p.address, b.length, at);
      if (e != 0) throw _err('likha nahi gaya', e);
    } finally {
      _free(p);
    }
  }

  static Future<int> _put(int fd, int addr, int len, int at) => Isolate.run(() => _loop(fd, addr, len, at));

  static int _loop(int fd, int addr, int len, int at) {
    var n = 0;
    while (n < len) {
      final w = _write(fd, Pointer<Uint8>.fromAddress(addr + n), len - n, at + n);
      if (w > 0) {
        n += w;
        continue;
      }
      final e = _errno().value;
      if (w < 0 && e == 4) continue; // EINTR
      return w == 0 || e == 0 ? 5 : e;
    }
    return 0;
  }

  Future<void> close() async {
    if (_raf != null) {
      await _raf.close();
    } else {
      _close(_fd);
    }
  }
}

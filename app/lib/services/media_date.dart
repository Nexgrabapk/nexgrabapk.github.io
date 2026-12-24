import 'dart:io';
import 'dart:typed_data';

import 'big_file.dart';

/// Gallery / WhatsApp video ko us tareekh par rakhte hain jo MP4 ke andar likhi ho. X, Instagram waghera ki file mein
/// upload ka purana din hota hai, is liye nayi download neeche chali jati thi. Yahan us ki jagah abhi ka waqt likho.
class MediaDate {
  MediaDate._();
  static const _mac = 2082844800; // 1904 se 1970 tak seconds

  static Future<bool> stampNow(String path, {DateTime? now}) async {
    if (!RegExp(r'\.(mp4|m4v|mov|m4a|3gp)$', caseSensitive: false).hasMatch(path)) return false;
    final t = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000 + _mac;
    final f = File(path);
    final raf = await f.open();
    int? at;
    var v1 = false;
    try {
      final len = await raf.length();
      // Dabbe (box) ek ek kar ke: moov ke andar mvhd
      Future<(int, int)?> find(String want, int from, int to) async {
        var p = from;
        while (p + 8 <= to) {
          await raf.setPosition(p);
          final h = ByteData.sublistView(await raf.read(16));
          if (h.lengthInBytes < 8) return null;
          var size = h.getUint32(0), head = 8;
          final type = String.fromCharCodes([for (var i = 4; i < 8; i++) h.getUint8(i)]);
          if (size == 1 && h.lengthInBytes == 16) {
            size = h.getUint32(8) * 0x100000000 + h.getUint32(12);
            head = 16;
          } else if (size == 0) {
            size = to - p;
          }
          if (size < head) return null;
          if (type == want) return (p + head, p + size > to ? to : p + size);
          p += size;
        }
        return null;
      }

      final moov = await find('moov', 0, len);
      final mvhd = moov == null ? null : await find('mvhd', moov.$1, moov.$2);
      if (mvhd == null || mvhd.$2 - mvhd.$1 < 20) return false;
      await raf.setPosition(mvhd.$1);
      v1 = (await raf.read(1)).first == 1;
      at = mvhd.$1 + 4;
    } finally {
      await raf.close();
    }
    final b = ByteData(v1 ? 16 : 8);
    if (v1) {
      b
        ..setUint32(4, t)
        ..setUint32(12, t);
    } else {
      b
        ..setUint32(0, t)
        ..setUint32(4, t);
    }
    final w = await BigFile.open(path);
    try {
      await w.write(b.buffer.asUint8List(), at);
    } finally {
      await w.close();
    }
    return true;
  }
}

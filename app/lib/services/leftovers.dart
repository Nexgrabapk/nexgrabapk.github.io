import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'downloads.dart';

/// List se hataye gaye / purane version ke adhoore downloads ka bacha hua data. Mukammal files ko kabhi nahi chherta.
class Leftovers {
  Leftovers._();

  static final _own = RegExp(r'^(.+)\.(?:nxpart|parts|parts\.tmp|part\d{1,3}(?:\.t)?)$');

  /// Is naam ki adhoori file kis asli file ki hai (hamari na ho to null)
  static String? baseOf(String path) => _own.firstMatch(path)?.group(1);

  /// [dirs] mein se wo adhoori files jin ki entry ab list mein nahi ([keep] = list ki namukammal entries ki jagah)
  /// Sirf file ka naam (raaste ka / aur \ ka farq, /sdcard waghera beech mein na aaye)
  static String _name(String p) => p.split(RegExp(r'[/\\]')).last.toLowerCase();

  static Future<List<File>> scan(Iterable<Directory> dirs, Set<String> keep) async {
    final out = <File>[];
    final safe = keep.map(_name).toSet();
    for (final d in dirs) {
      try {
        final files = (await d.list().toList()).whereType<File>().toList();
        // Doosre programs ki ".part1" jaisi file na mite: sirf wo jin ke saath hamari .nxpart / .parts ho
        final ours = {
          for (final f in files)
            if (f.path.endsWith('.nxpart') || f.path.endsWith('.parts')) baseOf(f.path)
        };
        for (final f in files) {
          final b = baseOf(f.path);
          if (b != null && ours.contains(b) && !safe.contains(_name(b))) out.add(f);
        }
      } catch (_) {}
    }
    return out;
  }

  /// Pichli install ki files mein se adhoore tukre jo list ki kisi namukammal entry ke nahi
  static List<Map> pickOld(List<Map> all, Iterable<String> keep) {
    final safe = keep.map(_name).toSet();
    return [
      for (final m in all)
        if (baseOf('${m['name']}') case final b? when !safe.contains(_name(b))) m
    ];
  }

  /// List ki namukammal entries ki files (inhein kabhi mat chhero)
  static Set<String> get keep => {
        for (final e in Downloads.I.items)
          if (e.status != DlStatus.done) e.path
      };

  static Future<Directory> ytTemp(String id) async => Directory('${(await getTemporaryDirectory()).path}/ytdlp/$id');

  static Future<List<FileSystemEntity>> find() async {
    final items = Downloads.I.items;
    final open = items.where((e) => e.status != DlStatus.done).toList();
    final main = await Downloads.saveDir();
    final dirs = {main.path, for (final e in items) if (e.dir.isNotEmpty) e.dir}.map(Directory.new);
    final out = <FileSystemEntity>[...await scan(dirs, {for (final e in open) e.path})];
    if (Platform.isAndroid) {
      // yt-dlp ke adhoore tukre (YouTube waghera)
      try {
        final ids = {for (final e in open) e.id};
        final yt = Directory('${(await getTemporaryDirectory()).path}/ytdlp');
        if (await yt.exists()) {
          await for (final e in yt.list()) {
            if (e is Directory && !ids.contains(e.path.split('/').last)) out.add(e);
          }
        }
      } catch (_) {}
    }
    return out;
  }

  static Future<int> size(List<FileSystemEntity> l) async {
    var n = 0;
    for (final e in l) {
      try {
        if (e is File) {
          n += await e.length();
        } else if (e is Directory) {
          await for (final f in e.list(recursive: true)) {
            if (f is File) n += await f.length();
          }
        }
      } catch (_) {}
    }
    return n;
  }

  static Future<void> clean(List<FileSystemEntity> l) async {
    for (final e in l) {
      try {
        await e.delete(recursive: true);
      } catch (_) {}
    }
  }
}

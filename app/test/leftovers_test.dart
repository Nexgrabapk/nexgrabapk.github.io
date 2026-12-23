import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/services/leftovers.dart';

void main() {
  test('sirf list se hataye gaye adhoore downloads; mukammal, list wale aur doosron ki files mehfooz', () async {
    final d = await Directory.systemTemp.createTemp('lo');
    for (final n in [
      'film.mkv', 'hataya.mkv.nxpart', 'hataya.mkv.parts', 'hataya.mkv.part3.t', 'purana.zip.parts', 'purana.zip.part0', //
      'chal.mkv.nxpart', 'chal.mkv.parts', 'meri.part1', 'kitab.part1.rar'
    ]) {
      await File('${d.path}/$n').writeAsString('x');
    }
    final l = await Leftovers.scan([d], {r'C:\Kahin\Aur\Chal.mkv'});
    expect(l.map((f) => f.path.split(Platform.pathSeparator).last).toSet(),
        {'hataya.mkv.nxpart', 'hataya.mkv.parts', 'hataya.mkv.part3.t', 'purana.zip.parts', 'purana.zip.part0'});
    await Leftovers.clean(l);
    expect(await d.list().length, 5);
    await d.delete(recursive: true);
  });
}

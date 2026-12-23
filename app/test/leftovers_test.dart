import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/services/leftovers.dart';
import 'package:nexgrab/services/page_web.dart';
import 'package:nexgrab/services/ytdlp.dart';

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

  test('pichli install ki files: sirf adhoore tukre, list wali aur mukammal mehfooz', () {
    final all = [
      for (final n in ['a.mkv', 'a.mkv.nxpart', 'b.zip.part0', 'chal.mkv.nxpart', 'chal.mkv.parts', 'x.part1.rar']) {'name': n}
    ];
    expect([for (final m in Leftovers.pickOld(all, ['/x/chal.mkv', ''])) m['name']], ['a.mkv.nxpart', 'b.zip.part0']);
  });

  test('kisi aur site ka error YouTube ka naam nahi leta', () {
    const note = 'please report this issue on  https://github.com/yt-dlp/yt-dlp/issues?q= , filling out the appropriate '
        'issue template. Confirm you are on the latest version using  yt-dlp -U';
    final e = YtDlp.nice("[Site] 12: An extractor error has occurred. (caused by KeyError('videoModel')); $note");
    expect(e, isNot(contains('YouTube')));
    expect(e, contains('KeyError')); // Tor wala raasta isi se pehchanta hai
    expect(YtDlp.nice('[youtube] x: Sign in to confirm you’re not a bot. Use --cookies'), contains('YouTube'));
  });

  test('chhupa browser: ishtehar aur preview nahi, m3u8 alag', () {
    final (h, m) = PageWeb.sort(['https://a.b/ads/x.mp4', 'https://a.b/v.m3u8?x=1', 'https://a.b/full.mp4', 'https://a.b/thumb/1.mp4']);
    expect(h, ['https://a.b/v.m3u8?x=1']);
    expect(m, ['https://a.b/full.mp4']);
  });
}

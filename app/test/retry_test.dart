import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/services/api.dart';
import 'package:nexgrab/services/downloads.dart';
import 'package:nexgrab/services/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const url = 'https://x.com/i/status/1';
  VideoInfo info(List<Quality> q, [String t = 'a']) =>
      VideoInfo(url: url, title: t, thumbnail: '', uploader: '', duration: '', platform: 'X / Twitter', qualities: q);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Settings.init();
    Downloads.I.items.clear();
  });

  // Purani version mein Retry ne raasta badal kar 'ytdlp:688' kar diya tha: wo entry bhi theek honi chahiye
  for (final old in ['direct:mp4|https://v/old.mp4', 'ytdlp:688']) {
    test('X: Retry post se naya link leta hai, login wale raaste par nahi jata ($old)', () async {
      final asked = <String>[];
      Downloads.again = (u) async {
        asked.add(u);
        return info(const [Quality('direct:mp4|http://127.0.0.1:9/new.mp4', 'Video 1 - 688p (phone)'), Quality('ytdlp:audio', 'MP3 Audio')]);
      };
      final it = Downloads.I.start(info(const []), Quality(old, 'Video 1 - 688p (phone)'), later: true)
        ..held = false
        ..status = DlStatus.failed;
      Downloads.I.retry(it);
      await Future.delayed(const Duration(milliseconds: 50));
      expect(asked, [url]);
      expect(Downloads.I.items.single, same(it));
      expect(it.qid, 'direct:mp4|http://127.0.0.1:9/new.mp4');
      expect(it.isYtdlp, isFalse);
      Downloads.I.items.clear();
    });
  }

  test('X: naya link na mile to saaf wajah, login ka ilzaam nahi', () async {
    Downloads.again = (u) async => null;
    final it = Downloads.I.start(info(const []), const Quality('direct:mp4|x', 'Video 1 - 688p (phone)'), later: true)
      ..held = false
      ..status = DlStatus.failed;
    Downloads.I.retry(it);
    await Future.delayed(const Duration(milliseconds: 50));
    expect(it.status, DlStatus.failed);
    expect(it.error, contains('naya link nahi mila'));
  });

  test('wahi video / photo chuni jati hai', () {
    const qs = [
      Quality('direct:mp4|1', 'Video 1 - 720p (phone)'),
      Quality('direct:mp4|2', 'Video 2 - 480p (phone)'),
      Quality('direct:jpg|3', 'Photo 1 (original)'),
      Quality('ytdlp:audio', 'MP3 Audio'),
    ];
    expect(Downloads.sameOf(qs, 'Video 2 - 480p (phone)')!.id, 'direct:mp4|2');
    expect(Downloads.sameOf(qs, 'Video 2 - 360p (phone)')!.id, 'direct:mp4|2');
    expect(Downloads.sameOf(qs, 'Photo 1 (original)')!.id, 'direct:jpg|3');
    expect(Downloads.sameOf(qs, 'Photo 5 (original)'), isNull);
  });

  test('aadha kata emoji naam mein "�" nahi banata', () {
    expect(Api.whole('abc\uD83D'), 'abc');
    expect(Api.whole('\uDE00x\uFFFD'), 'x');
    expect(Api.whole('salam 😀👨‍👩‍👧 اردو'), 'salam 😀👨‍👩‍👧 اردو');
    final it = Downloads.I.start(info(const [], '\uFFFD'), const Quality('direct:mp4|x', 'Video 1 - 688p (phone)'), later: true);
    expect(it.title, 'X / Twitter video');
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/services/api.dart';
import 'package:nexgrab/services/local_extract.dart';
import 'package:nexgrab/services/page_find.dart';
import 'package:nexgrab/services/page_web.dart';
import 'package:nexgrab/services/ytdlp.dart';

const snap = 'https://www.snapchat.com/spotlight/W7_EDabc?share_id=x&locale=en-US';

/// Asli Snapchat page jaisa: video ka link ".27.IRZXSOY" par khatam, kahin .mp4 nahi
class _Net implements HttpClientAdapter {
  _Net(this.pages);
  final Map<String, (int, String, String)> pages; // host+path -> (code, type, body)
  final asked = <String>[];
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? s, Future<void>? c) async {
    asked.add('${o.uri.host}${o.uri.path}');
    final p = pages['${o.uri.host}${o.uri.path}'] ?? (404, 'text/html', '');
    return ResponseBody.fromBytes(utf8.encode(p.$3), p.$1, headers: {
      Headers.contentTypeHeader: [p.$2],
      if (p.$1 == 206) 'content-range': ['bytes 0-0/2097152'],
    });
  }
}

void main() {
  test('Snapchat: bina .mp4 wala video link milta hai', () async {
    final net = _Net({
      'www.snapchat.com/spotlight/W7_EDabc': (200, 'text/html', '''<html><head>
<meta property="og:title" content="Funny &amp; Kasti"/><meta content="https://bolt.sc-cdn.net/i.jpg" property="og:image">
<meta property="og:video" content="https://bolt.sc-cdn.net/z/abc.27.IRZXSOY?mo=1&amp;uc=46"/>
<meta property="og:video:type" content="video/mp4"><meta property="og:video:width" content="1080"><meta property="og:video:height" content="1920"></head></html>'''),
      'bolt.sc-cdn.net/z/abc.27.IRZXSOY': (206, 'video/mp4', 'x'),
    });
    final i = await PageFind.snap(snap, via: Dio()..httpClientAdapter = net);
    expect(i!.title, 'Funny & Kasti');
    expect(i.platform, 'Snapchat');
    expect(i.qualities.single.id, 'direct:mp4|https://bolt.sc-cdn.net/z/abc.27.IRZXSOY?mo=1&uc=46');
    expect(i.qualities.single.label, '1080p (MP4)');
    expect(i.qualities.single.size, '2.0 MB');
  });

  test('Snapchat: meta na ho to page ke data se wahi video, doosri nahi', () {
    final d = {'props': {'pageProps': {'spotlightFeed': {'spotlightStories': [
      {'story': {'storyId': {'value': 'other'}}, 'metadata': {'videoMetadata': {'contentUrl': 'https://a/other'}}},
      {'story': {'storyId': {'value': 'W7_EDabc'}}, 'metadata': {'videoMetadata': {'contentUrl': 'https://a/mine'}}},
    ]}}}};
    expect(PageFind.named(snap, '<script id="__NEXT_DATA__" type="application/json">${jsonEncode(d)}</script>'), ['https://a/mine']);
  });

  test('og:video jo sirf player ka page ho, video nahi ginta', () async {
    final net = _Net({'p.com/embed': (200, 'text/html', '<html>')});
    final i = await PageFind.fromHtml(Dio()..httpClientAdapter = net, 'https://p.com/v', '<meta property="og:video" content="https://p.com/embed">');
    expect(i, isNull);
  });

  Map post(Map m) => {'title': 'Post', 'author': 'ali', ...m};
  test('Reddit: gallery, crosspost aur doosri site ka link', () async {
    final g = PageFind.redditPost('u', post({
      'gallery_data': {'items': [{'media_id': 'a'}, {'media_id': 'b'}]},
      'media_metadata': {'a': {'s': {'u': 'https://preview.redd.it/a.jpg?w=1&amp;s=2'}}, 'b': {'s': {'gif': 'https://i.redd.it/b.gif'}}},
    }))!;
    expect(g.qualities.map((q) => q.id), ['direct:jpg|https://preview.redd.it/a.jpg?w=1&s=2', 'direct:gif|https://i.redd.it/b.gif']);
    final v = {'reddit_video': {'fallback_url': 'https://v.redd.it/x/CMAF_720.mp4?source=fallback', 'hls_url': 'https://v.redd.it/x/HLSPlaylist.m3u8?a=1&amp;v=1', 'height': 720}};
    final c = PageFind.redditPost('u', post({'secure_media': null, 'media': null, 'crosspost_parent_list': [{'secure_media': v}]}))!;
    expect(c.qualities.single.id, YtDlp.supported ? 'ytdlpurl:https://v.redd.it/x/HLSPlaylist.m3u8?a=1&v=1' : contains('CMAF_720.mp4'));

    final net = _Net({
      'www.reddit.com/comments/abc1/.json': (200, 'application/json', jsonEncode([{'data': {'children': [{'data': post({'url_overridden_by_dest': 'https://streamable.com/moo'})}]}}])),
    });
    String? other;
    await PageFind.reddit('https://www.reddit.com/r/videos/comments/abc1/title/', via: Dio()..httpClientAdapter = net, other: (u) async {
      other = u;
      return VideoInfo(url: u, title: 't', thumbnail: '', uploader: '', duration: '', platform: '', qualities: const []);
    });
    expect(other, 'https://streamable.com/moo');
  });

  test('Reddit ke page ka player: bari quality pehle', () {
    final q = PageWeb.named([{'u': 'https://packaged-media.redd.it/a?x=1', 'h': 360}, {'u': 'https://packaged-media.redd.it/b', 'h': 720}, {'u': 'blob:x', 'h': 9}]);
    expect(q.map((e) => e.label), ['720p (MP4)', '360p (MP4)']);
  });

  test('Tor par nahi, magar page parha jata hai; error mein asal wajah', () {
    expect(Api.noTor(snap), isTrue);
    expect(Api.noTor('https://notreddit.com/x'), isFalse);
    expect(Api.platformOf('https://www.reddit.com/r/x/s/abc'), 'Reddit');
    final e = YtDlp.nice('[SnapchatSpotlight] W7: Unable to download webpage: HTTP Error 403: Forbidden (caused by <HTTPError>)');
    expect(e, contains('HTTP 403'));
    expect(YtDlp.isBlockedError(e), isTrue);
    expect(File('lib/services/page_web.dart').existsSync(), isTrue);
  });

  test('page par har format ki video milti hai, sirf mp4 nahi', () async {
    for (final x in ['mp4', 'avi', 'mkv', 'wmv', 'flv', 'mov', 'webm', 'mpg', 'mpeg', '3gp', 'ts', 'm4v', 'ogv', 'vob', 'AVI']) {
      final net = _Net({'s.com/p': (200, 'text/html', '<title>T</title><a href="https://cdn.s.com/a/film_720p.$x?k=1&amp;z=2">x</a><script src="https://s.com/a.tsx"></script><a href="https://x.ts.com/p">')});
      final i = await LocalExtract.pageMedia('https://s.com/p', via: Dio()..httpClientAdapter = net);
      expect(i!.qualities.single.id, 'direct:${x.toLowerCase()}|https://cdn.s.com/a/film_720p.$x?k=1&z=2', reason: x);
      expect(i.qualities.single.label, '720p (${x.toUpperCase()})');
      expect(Api.isDirect('https://cdn.s.com/a/film.$x?k=1'), isTrue, reason: x);
    }
  });

  test('link mein format na likha ho to server ke content-type se', () async {
    for (final (ct, x) in [('video/x-msvideo', 'avi'), ('video/x-matroska', 'mkv'), ('video/webm', 'webm'), ('video/quicktime', 'mov'), ('video/mp2t', 'ts'), ('video/mp4', 'mp4')]) {
      final net = _Net({'p.com/f/123': (206, ct, 'x')});
      final i = await PageFind.fromHtml(Dio()..httpClientAdapter = net, 'https://p.com/v', '<meta property="og:video" content="https://p.com/f/123">');
      expect(i!.qualities.single.id, 'direct:$x|https://p.com/f/123');
    }
    final (hls, files) = PageWeb.sort(['https://a/x.mpd?1', 'https://a/x.m3u8', 'https://a/x.avi']);
    expect((hls.length, files.length), (2, 1));
  });
}

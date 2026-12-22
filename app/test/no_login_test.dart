import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/services/fb_embed.dart';
import 'package:nexgrab/services/x_post.dart';

const u = 'https://x.com/i/status/1';

/// Naqli server: fx mana kare, vx browser jaise naam ko 403 aur app ke asli naam ko video de
class _Fake implements HttpClientAdapter {
  final asked = <String>[];
  bool vxBlocked = false;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? s, Future<void>? c) async {
    asked.add(o.uri.host);
    ResponseBody json(int code, Object d) => ResponseBody.fromString(jsonEncode(d), code, headers: {
          Headers.contentTypeHeader: ['application/json']
        });
    if (o.uri.host == 'api.fxtwitter.com') return json(401, {'code': 401, 'message': 'PRIVATE_TWEET'});
    if (vxBlocked || '${o.headers['User-Agent']}'.contains('Mozilla')) {
      return ResponseBody.fromString('<html>Just a moment...</html>', 403, headers: {
        Headers.contentTypeHeader: ['text/html']
      });
    }
    return json(200, {
      'text': 'hello https://t.co/x',
      'user_name': 'Ali',
      'media_extended': [
        {'type': 'video', 'url': 'https://video.twimg.com/a.mp4', 'thumbnail_url': 'https://pbs.twimg.com/a.jpg', 'size': {'width': 720, 'height': 1280}},
      ],
    });
  }
}

void main() {
  test('X: fx mana kare to vx se video, app ke asli naam ke saath', () async {
    expect(XPost.ua, isNot(contains('Mozilla')));
    final f = _Fake();
    final i = await XPost.fetch('1', u, via: Dio()..httpClientAdapter = f);
    expect(i, isNotNull);
    expect(XPost.hasVideo(i!), isTrue);
    expect(i.title, 'hello');
    expect(i.qualities.first.label, 'Video 1 - 720p (phone)');
    expect(f.asked, ['api.fxtwitter.com', 'api.vxtwitter.com']);
  });

  test('X: sab mana karein to null aur har raaste ka jawab likha ho', () async {
    final f = _Fake()..vxBlocked = true;
    expect(await XPost.fetch('1', u, via: Dio()..httpClientAdapter = f), isNull);
    expect(XPost.lastWhy, 'fx 401, vx 403, fx1 401');
  });

  test('X: fx ka naya aur purana jawab, photo aur link-card', () {
    final v2 = {'code': 200, 'status': {'text': 'a', 'author': {'name': 'B'}, 'media': {'videos': [{'url': 'https://video.twimg.com/b.mp4', 'width': 1920, 'height': 1080, 'type': 'video'}]}}};
    final v1 = {'code': 200, 'tweet': (v2['status'] as Map)};
    for (final d in [v2, v1]) {
      expect(XPost.fromFx('1', u, d)!.qualities.single.label, 'Video 1 - 1080p (phone)');
    }
    final p = XPost.fromFx('1', u, {'status': {'media': {'photos': [{'url': 'https://pbs.twimg.com/c.png'}]}}})!;
    expect(XPost.hasVideo(p), isFalse);
    String? host;
    expect(XPost.fromFx('1', u, {'status': {'text': 'dekho https://spam.example/x'}}, onlyLink: (h) => host = h), isNull);
    expect(host, 'spam.example');
    expect(XPost.fromFx('1', u, {'status': {'type': 'tombstone', 'reason': 'deleted'}}), isNull);
  });

  test('Facebook embed page se HD / SD link', () {
    final i = FbEmbed.parse('https://fb.watch/a', r'<title>Meri &amp; video</title>{"browser_native_hd_url":"https:\/\/video.fbcdn.net\/hd.mp4?a=1\u0026b=2","browser_native_sd_url":"https:\/\/video.fbcdn.net\/sd.mp4"}')!;
    expect(i.title, 'Meri & video');
    expect(i.qualities.map((q) => q.id), ['direct:mp4|https://video.fbcdn.net/hd.mp4?a=1&b=2', 'direct:mp4|https://video.fbcdn.net/sd.mp4']);
    expect(FbEmbed.parse('x', '{"hd_src":null,"sd_src":null}'), isNull);
    expect(FbEmbed.canonical(Uri.parse('https://www.facebook.com/login/?next=https%3A%2F%2Fwww.facebook.com%2Freel%2F12')), 'https://www.facebook.com/reel/12');
    expect(FbEmbed.isFb('https://m.facebook.com/reel/1'), isTrue);
  });

  test('login (cookies) hatane wala kaam sirf X par ya user ke apne button se', () {
    final m = File('lib/main.dart').readAsStringSync();
    final hosts = RegExp(r"clearCookies\('([^']+)'\)").allMatches(m).map((x) => x.group(1)).toSet();
    expect(hosts, {'https://x.com/', 'https://twitter.com/'});
  });
}

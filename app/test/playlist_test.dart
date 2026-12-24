import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexgrab/screens/home_screen.dart';
import 'package:nexgrab/services/ytdlp.dart';
import 'package:nexgrab/services/ytdlp_desktop.dart';

void main() {
  test('playlist / mix link pehchan', () {
    const mix = 'https://www.youtube.com/watch?v=aaaaaaaaaaa&list=RDbbbbbbbbbbb&index=6';
    expect([YtDlp.hasList(mix), YtDlp.isMix(mix), YtDlp.isListPage(mix)], [true, true, false]);
    const pl = 'https://m.youtube.com/playlist?list=PLxyz';
    expect([YtDlp.hasList(pl), YtDlp.isMix(pl), YtDlp.isListPage(pl)], [true, false, true]);
    for (final u in ['', 'https://youtu.be/aaaaaaaaaaa', 'https://a.b/watch?list=PL1', 'https://notyoutube.com/x?list=PL1']) {
      expect(YtDlp.hasList(u), false, reason: u);
    }
  });

  test('playlist: dohraye, private aur bina id wale nahi', () {
    final (n, l) = YtDlp.parseList({
      'title': 'My Mix',
      'entries': [
        {'id': 'aaaaaaaaaaa', 'title': 'Ek'},
        {'id': 'bbbbbbbbbbb', 'title': '[Private video]'},
        {'id': 'aaaaaaaaaaa', 'title': 'Ek'},
        null,
        {'id': 'UCchannel', 'title': 'x'},
        {'id': 'c-c_ccccccc', 'title': 'گانا'},
      ]
    });
    expect(n, 'My Mix');
    expect(l, [('Ek', 'https://www.youtube.com/watch?v=aaaaaaaaaaa'), ('گانا', 'https://www.youtube.com/watch?v=c-c_ccccccc')]);
    expect(YtDlp.parseList(null).$2, isEmpty);
  });

  test('Windows codepage wala jawab: FormatException nahi, asal wajah nazar aaye', () async {
    final b = [...ascii.encode('ERROR: [youtube] ujtwJ2z7QrY: Sign in to confirm you'), 0x92, ...ascii.encode('re not a bot.')];
    expect(() => utf8.decode(b), throwsA(predicate((e) => '$e'.contains('extension byte (at offset 52)')))); // user wala error
    final t = await Stream.value(b).transform(DesktopYtDlp.text).join();
    expect(YtDlp.isBotBlock(YtDlp.nice(t)), true);
  });

  testWidgets('playlist ka button sirf playlist / mix link par', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: HomeScreen(onStarted: () {}))));
    Future<void> put(String u) async {
      await t.enterText(find.byType(TextField).first, u);
      await t.pump();
    }

    await put('https://www.youtube.com/watch?v=aaaaaaaaaaa');
    expect(find.byIcon(Icons.playlist_play_rounded), findsNothing);
    await put('https://www.youtube.com/watch?v=aaaaaaaaaaa&list=RDbbbbbbbbbbb');
    expect(find.text('Poora mix (50 videos tak)'), findsOneWidget);
    await put('https://www.youtube.com/watch?v=aaaaaaaaaaa&list=PLbbb');
    expect(find.text('Poori playlist (sab videos)'), findsOneWidget);
  });
}

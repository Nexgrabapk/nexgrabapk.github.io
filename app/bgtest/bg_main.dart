// Sirf emulator test ke liye
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nexgrab/desktop/pc_dialogs.dart';
import 'package:nexgrab/main.dart' as app;
import 'package:nexgrab/screens/player_screen.dart';

// ignore: avoid_print
void log(String s) => print('NXC $s');
Future<void> wait(int ms) => Future.delayed(Duration(milliseconds: ms));

/// Aakhri (sab se oopar wala) button kahan hai: asli pixel
Future<bool> tap(bool Function(Widget) f, String n) async {
  Element? hit;
  void walk(Element e) {
    if (f(e.widget)) hit = e;
    e.visitChildren(walk);
  }

  WidgetsBinding.instance.rootElement!.visitChildren(walk);
  final b = hit?.renderObject;
  if (b is! RenderBox || !b.hasSize) {
    log('$n nahi mila');
    return false;
  }
  final r = WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio;
  final o = b.localToGlobal(b.size.center(Offset.zero)) * r;
  log('TAP ${o.dx.round()} ${o.dy.round()} $n');
  return true;
}

Future<void> main(List<String> args) async {
  await app.main(args);
  await wait(9000);
  var k = 0;
  for (final v in ['wide', 'tall', 'ghuma']) {
    final path = 'http://10.0.2.2:8099/$v.mp4';
    final nav = PcDialogs.navKey.currentState!;
    unawaited(nav.push(MaterialPageRoute(builder: (_) => PlayerScreen(items: [PlayItem(path, v)]))));
    await wait(6000);
    log('$v chal rahi=${PlayerScreen.last?.state.playing} at=${PlayerScreen.last?.state.position} naap ${PlayerScreen.last?.state.width}x${PlayerScreen.last?.state.height} noGl=${PlayerScreen.noGl}');
    Future<void> show() async {
      final s = WidgetsBinding.instance.platformDispatcher.views.first.physicalSize;
      log('TAP ${(s.width / 2).round()} ${(s.height * 0.35).round()} controls');
      await wait(1500);
    }

    bool f(Widget w) => w.runtimeType.toString() == 'MaterialFullscreenButton';
    bool turn(Widget w) => w is Icon && w.icon == Icons.screen_rotation_rounded;
    if (v == 'wide') {
      await show();
      log('SHOT ${++k} $v chhota');
      await wait(4500);
    }
    // Button nazar aa raha ho to dabao, warna pehle controls bulao
    if (!await tap(f, 'full')) {
      await show();
      await tap(f, 'full');
    }
    await wait(3000);
    log('naap ab ${PlayerScreen.last?.state.width}x${PlayerScreen.last?.state.height}');
    if (!await tap((w) => false, 'x')) await show();
    log('SHOT ${++k} $v full');
    await wait(5000);
    if (v == 'tall') {
      await show();
      await tap(turn, 'ghumao');
      await wait(3000);
      log('SHOT ${++k} $v ghumao ke baad');
      await wait(3000);
    }
    if (v == 'wide') {
      await show();
      await tap(f, 'full se wapas');
      await wait(3000);
      log('SHOT ${++k} $v wapas');
      await wait(3000);
    }
    nav.popUntil((r) => r.isFirst);
    await wait(3000);
  }
  log('KHATAM');
}

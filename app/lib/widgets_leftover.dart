import 'dart:io';

import 'package:flutter/material.dart';

import 'services/bg.dart';
import 'services/downloads.dart';
import 'services/leftovers.dart';
import 'theme.dart';

/// Hamesha nazar aane wali line: "Purana adhoora data: 2.1 GB  [Saaf karein]"
class LeftoverBar extends StatefulWidget {
  const LeftoverBar({super.key});

  @override
  State<LeftoverBar> createState() => _LeftoverBarState();
}

class _LeftoverBarState extends State<LeftoverBar> {
  int _size = 0, _free = -1, _count = -1;

  @override
  void initState() {
    super.initState();
    Downloads.I.addListener(_watch);
    _look();
  }

  @override
  void dispose() {
    Downloads.I.removeListener(_watch);
    super.dispose();
  }

  // Sirf entries barhne / hatne par dobara dekho (har progress par nahi)
  void _watch() {
    if (Downloads.I.items.length != _count) _look();
  }

  Future<void> _look() async {
    _count = Downloads.I.items.length;
    final n = await Leftovers.size(await Leftovers.find());
    final f = await Bg.free((await Downloads.saveDir()).path);
    if (mounted) {
      setState(() {
        _size = n;
        _free = f;
      });
    }
  }

  void _say(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _clean({bool ask = false}) async {
    var old = <Map>[];
    var allowed = !Platform.isAndroid;
    if (Platform.isAndroid) {
      // Pichli install ka data: ijazat pehle se ho to khud shamil, warna sirf user ke kehne par poocho
      try {
        final all = await Bg.oldList(ask: ask);
        allowed = all != null;
        old = Leftovers.pickOld(all ?? const [], Leftovers.keep);
      } catch (_) {}
    }
    final mine = await Leftovers.find();
    final names = {for (final e in mine) e.path.split(RegExp(r'[/\\]')).last};
    old.removeWhere((m) => names.contains(m['name'])); // do dafa na gino
    final n = await Leftovers.size(mine) + old.fold<int>(0, (a, m) => a + ((m['size'] as int?) ?? 0));
    if (!mounted) return;
    final list = [...names, for (final m in old) '${m['name']}'];
    if (list.isEmpty && allowed) return _say('Koi adhoora data nahi, sab saaf hai');
    final pick = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: NX.card,
        title: Text(list.isEmpty ? 'Is install ka koi adhoora data nahi' : '${fmtBytes(n)} adhoora data mila'),
        content: SingleChildScrollView(
          child: Text([
            if (list.isNotEmpty) 'Mukammal files aur list wale downloads ko kuch nahi hoga.\n\n${list.take(30).join('\n')}',
            if (list.length > 30) '+ ${list.length - 30} aur',
            if (!allowed)
              'App pehle uninstall hui thi to us waqt ka data Android ki ijazat ke baghair nazar nahi aata. '
                  'Ijazat ek dafa: "Use this folder" phir "Allow".',
          ].join('\n\n')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          if (!allowed) TextButton(onPressed: () => Navigator.pop(c, 'old'), child: const Text('Pichli install bhi dekhein')),
          if (list.isNotEmpty)
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: NX.red),
              onPressed: () => Navigator.pop(c, 'del'),
              child: const Text('Mita dein'),
            ),
        ],
      ),
    );
    if (pick == 'old') return _clean(ask: true);
    if (pick != 'del') return;
    // Dialog khula tha to list badal sakti hai: sirf wo jo ab bhi bekaar ho
    final now = {for (final e in await Leftovers.find()) e.path};
    await Leftovers.clean(mine.where((e) => now.contains(e.path)).toList());
    final del = Leftovers.pickOld(old, Leftovers.keep);
    var gone = 0;
    if (del.isNotEmpty) gone = await Bg.oldDelete([for (final m in del) '${m['uri']}']);
    await _look();
    if (mounted) _say(gone < del.length ? '${del.length - gone} files nahi mit sakin' : 'Purana data saaf ho gaya');
  }

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Icon(Icons.delete_sweep_rounded, size: 18, color: NX.muted),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
            'Purana adhoora data${_size > 0 ? ': ${fmtBytes(_size)}' : ''}${_free >= 0 ? '\nPhone mein khaali: ${fmtBytes(_free)}' : ''}',
            style: TextStyle(color: NX.muted, fontSize: 12)),
      ),
      TextButton(
        style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: NX.red),
        onPressed: _clean,
        child: const Text('Saaf karein', style: TextStyle(fontSize: 12)),
      ),
    ]);
  }
}

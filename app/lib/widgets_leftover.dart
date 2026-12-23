import 'package:flutter/material.dart';

import 'services/downloads.dart';
import 'services/leftovers.dart';
import 'theme.dart';

/// "Purana adhoora data: 2.1 GB  [Saaf karein]" - kuch na ho to nazar nahi aata
class LeftoverBar extends StatefulWidget {
  final bool always; // Settings mein: kuch na ho to bhi batao
  const LeftoverBar({super.key, this.always = false});

  @override
  State<LeftoverBar> createState() => _LeftoverBarState();
}

class _LeftoverBarState extends State<LeftoverBar> {
  int? _size;
  int _count = -1;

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
    if (mounted) setState(() => _size = n);
  }

  Future<void> _clean() async {
    final l = await Leftovers.find();
    final n = await Leftovers.size(l);
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: NX.card,
        title: const Text('Adhoora data saaf karein?'),
        content: Text('${fmtBytes(n)} un downloads ka hai jo list se hat chuke hain. Mukammal files aur list wale downloads '
            'ko kuch nahi hoga.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: NX.red),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Saaf karein'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    // Dialog khula tha to list badal sakti hai: sirf wo jo ab bhi bekaar ho
    final now = {for (final e in await Leftovers.find()) e.path};
    await Leftovers.clean(l.where((e) => now.contains(e.path)).toList());
    await _look();
  }

  @override
  Widget build(BuildContext context) {
    final n = _size ?? 0;
    if (n == 0 && !widget.always) return const SizedBox.shrink();
    return Row(children: [
      Icon(Icons.delete_sweep_rounded, size: 18, color: NX.muted),
      const SizedBox(width: 6),
      Expanded(
        child: Text(n == 0 ? 'Purana adhoora data: kuch nahi' : 'Purana adhoora data: ${fmtBytes(n)}',
            style: TextStyle(color: NX.muted, fontSize: 12)),
      ),
      if (n > 0)
        TextButton(
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: NX.red),
          onPressed: _clean,
          child: const Text('Saaf karein', style: TextStyle(fontSize: 12)),
        ),
    ]);
  }
}

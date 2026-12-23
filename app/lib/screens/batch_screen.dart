import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/batch.dart';
import '../theme.dart';

/// Excel jaisi list: har row mein ek link, sab ek saath download
class BatchScreen extends StatefulWidget {
  final VoidCallback onDownloads;
  const BatchScreen({super.key, required this.onDownloads});

  @override
  State<BatchScreen> createState() => _BatchScreenState();
}

class _BatchScreenState extends State<BatchScreen> {
  final b = Batch.I..load();
  final _ctrl = <BatchRow, TextEditingController>{};

  @override
  void dispose() {
    for (final c in _ctrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _say(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _paste() async {
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    final l = Batch.linksIn(t);
    if (l.isEmpty) return _say('Copy kiye hue text mein koi link nahi');
    final n = b.add(l);
    _say(n == l.length ? '$n links aa gaye' : '$n naye links, ${l.length - n} pehle se list mein thay');
  }

  Future<void> _file() async {
    try {
      final f = await openFile();
      if (f == null) return;
      final l = Batch.linksInFile(f.name, await f.readAsBytes());
      if (l.isEmpty) return _say('Is file mein koi link nahi mila');
      _say('${b.add(l)} naye links aa gaye');
    } catch (e) {
      _say('$e'.replaceFirst('Exception: ', ''));
    }
  }

  void _typed(BatchRow r, String t) {
    final l = Batch.linksIn(t);
    // Ek khaane mein kai links paste kiye: Excel ki tarah neeche rows mein phaila do
    if (l.length > 1) {
      final at = b.rows.indexOf(r);
      b.edit(r, '');
      _ctrl[r]?.clear();
      b.add(l, at: at);
    } else {
      b.edit(r, t);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Zyada links ek saath'), toolbarHeight: 48),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: b,
          builder: (context, _) {
            _ctrl.removeWhere((r, c) {
              if (b.rows.contains(r)) return false;
              WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
              return true;
            });
            final ok = b.count(RowState.ok), bad = b.count(RowState.fail);
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
                child: Row(children: [
                  Expanded(child: _tool(Icons.content_paste_rounded, 'Links paste', _paste)),
                  const SizedBox(width: 6),
                  Expanded(child: _tool(Icons.table_chart_rounded, 'Excel / CSV', _file)),
                  IconButton(
                    tooltip: 'List saaf',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.delete_sweep_rounded, color: NX.red),
                    onPressed: b.running ? null : b.clear,
                  ),
                ]),
              ),
              Expanded(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(border: Border.all(color: NX.line), borderRadius: BorderRadius.circular(8)),
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    Container(
                      color: NX.card2,
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(children: [
                        _no('#'),
                        Expanded(child: Text('Link', style: TextStyle(color: NX.muted, fontSize: 12, fontWeight: FontWeight.w700))),
                        SizedBox(width: 76, child: Text('Haal', style: TextStyle(color: NX.muted, fontSize: 12, fontWeight: FontWeight.w700))),
                      ]),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: b.rows.length,
                        itemBuilder: (_, i) => _row(i, b.rows[i]),
                      ),
                    ),
                  ]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final (id, name) in const [
                        ('best', 'Best'), ('1080', '1080p'), ('720', '720p'), ('480', '480p'), ('360', '360p'), ('audio', 'MP3') //
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(name),
                            selected: b.want == id,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) {
                              b.want = id;
                              b.changed();
                            },
                          ),
                        ),
                    ]),
                  ),
                  if (ok + bad > 0)
                    Row(children: [
                      Expanded(
                          child: Text('$ok shuru${bad > 0 ? ', $bad fail' : ''}, ${b.left - bad} baqi',
                              style: TextStyle(color: NX.muted, fontSize: 12))),
                      TextButton(
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        onPressed: () {
                          Navigator.pop(context);
                          widget.onDownloads();
                        },
                        child: const Text('Downloads dekhein'),
                      ),
                    ])
                  else
                    const SizedBox(height: 4),
                  b.running
                      ? NxButton(label: 'Roko', icon: Icons.stop_rounded, onTap: b.stop)
                      : NxButton(
                          label: b.left == 0 ? 'Download' : 'Sab download karo (${b.left})',
                          icon: Icons.download_rounded,
                          onTap: () => b.left == 0 ? _say('Pehle links dalein') : b.start(),
                        ),
                ]),
              ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _tool(IconData i, String t, VoidCallback f) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(38),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          side: BorderSide(color: NX.cyan.withValues(alpha: 0.5)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        onPressed: f,
        icon: Icon(i, size: 17),
        label: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis),
      );

  Widget _no(String t) =>
      SizedBox(width: 32, child: Text(t, textAlign: TextAlign.center, style: TextStyle(color: NX.muted, fontSize: 12)));

  Widget _row(int i, BatchRow r) {
    final c = _ctrl.putIfAbsent(r, () => TextEditingController(text: r.text));
    final (String t, Color col) = switch (r.state) {
      RowState.busy => ('Dhoond raha', NX.violet),
      RowState.ok => ('Shuru ✓', NX.green),
      RowState.fail => ('Fail', NX.red),
      RowState.idle => (r.url.isNotEmpty ? 'Tayyar' : (r.text.trim().isEmpty ? '' : 'Link nahi'), NX.muted),
    };
    return Container(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: NX.line))),
      child: Row(children: [
        _no('${i + 1}'),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: c,
              minLines: 1,
              maxLines: 2,
              keyboardType: TextInputType.url,
              readOnly: r.state == RowState.busy || r.state == RowState.ok,
              style: const TextStyle(fontSize: 12.5),
              decoration: const InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 8),
              ),
              onChanged: (t) => _typed(r, t),
            ),
            if (r.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text(r.note, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: col, fontSize: 11)),
              ),
          ]),
        ),
        SizedBox(width: 50, child: Text(t, style: TextStyle(color: col, fontSize: 11))),
        SizedBox(
          width: 26,
          child: r.text.isEmpty || r.state == RowState.busy
              ? null
              : InkWell(onTap: () => b.remove(r), child: Icon(Icons.close_rounded, size: 16, color: NX.muted)),
        ),
      ]),
    );
  }
}

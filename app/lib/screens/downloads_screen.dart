import 'package:flutter/material.dart';
import 'dart:io';

import 'package:share_plus/share_plus.dart';

import '../desktop/pc_dialogs.dart';
import '../config.dart';
import '../services/downloads.dart';
import '../services/settings.dart';
import '../services/ytdlp.dart';
import '../theme.dart';
import 'open_file.dart';
import '../widgets_leftover.dart';
import '../widgets/nx_thumb.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Downloads.I,
      builder: (context, _) {
        final items = Downloads.I.items;
        if (items.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.download_for_offline_outlined, size: 56, color: NX.muted),
                SizedBox(height: 8),
                Text('Abhi koi download nahi', style: TextStyle(color: NX.muted)),
                const Padding(padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8), child: LeftoverBar()),
              ],
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
          itemCount: items.length + 1,
          separatorBuilder: (_, i) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            if (i == 0) {
              return Column(mainAxisSize: MainAxisSize.min, children: [
              Row(
                children: [
                  Text('${items.length} files', style: TextStyle(color: NX.muted, fontSize: 12)),
                  const Spacer(),
                  TextButton.icon(
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () => askRemove(context, Downloads.I.items.where((e) => !e.active).toList()),
                    icon: const Icon(Icons.cleaning_services_rounded, size: 16),
                    label: const Text('Clear list', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              const LeftoverBar(),
              ]);
            }
            return _Tile(item: items[i - 1]);
          },
        );
      },
    );
  }
}

class _Tile extends StatelessWidget {
  final DownloadItem item;
  const _Tile({required this.item});

  /// "⚡ 8 hisse • 1.2 MB/s" - parallel download nazar aaye
  String _extra() {
    final b = StringBuffer();
    if (item.parts > 1) b.write('\n⚡ ${item.parts} hisse ek saath');
    if (item.speed > 0) b.write('${item.parts > 1 ? ' • ' : '\n'}${fmtBytes(item.speed)}/s');
    // Bacha hua waqt
    final avg = item.steady;
    if (avg > 0 && item.total > item.received && item.status == DlStatus.downloading) {
      final sec = (item.total - item.received) ~/ avg;
      final t = sec >= 3600 ? '${sec ~/ 3600} ghante ${(sec % 3600) ~/ 60} min' : sec >= 60 ? '${sec ~/ 60} min' : '$sec sec';
      b.write(' • $t baqi');
    }
    if (item.status == DlStatus.downloading && item.capWhy.isNotEmpty && item.parts > 0 && item.parts < Settings.connections) {
      b.write('\nBaqi connections ruke (${item.capWhy}), dobara koshish jaari');
    }
    if (item.status == DlStatus.downloading && item.sideMs[1] > 20000 && item.sideMs[0] > 5000) {
      b.write('\nApp saamne: ${fmtBytes(item.side(0))}/s, peeche: ${fmtBytes(item.side(1))}/s');
    }
    if (item.status == DlStatus.downloading && !item.isYtdlp && item.speed == 0 && item.why.isNotEmpty) {
      b.write('\nThora ruk kar khud chalegi: ${item.why}');
    }
    // 0% par atka lage to asal haal dikhao (kya chal raha hai)
    final ln = YtDlp.lines[item.id];
    if (item.active && item.isYtdlp && (item.pct ?? 0) < 0.005 && ln != null) b.write('\n$ln');
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final (String status, Color color) = switch (item.status) {
      DlStatus.queued => (item.tries > 0
          ? 'Ruka: ${item.why.isEmpty ? 'net ka rabta toota' : item.why}\nKhud wahin se dobara'
              '${item.retryAt != null && item.retryAt!.difference(DateTime.now()).inSeconds > 20 ? ' (${(item.retryAt!.difference(DateTime.now()).inSeconds / 60).ceil()} min mein)' : ''} - koshish ${item.tries}'
          : 'Line mein hai (baqi downloads ke baad)...', NX.muted),
      DlStatus.preparing => ('Tayyar ho raha hai...', NX.violet),
      DlStatus.downloading => (
          item.stage == 'merge'
              ? 'Hisse jor kar file bana rahi hai... (${fmtBytes(item.total)})'
              : item.pct != null
              ? (item.stage == 'convert'
                  ? 'H.264 mein convert: ${(item.pct! * 100).toStringAsFixed(0)}%'
                  : item.total > 0
                      ? '${(item.pct! * 100).toStringAsFixed(0)}% • ${fmtBytes(item.received)} / ${fmtBytes(item.total)}${_extra()}'
                      : '${(item.pct! * 100).toStringAsFixed(0)}%${_extra()}')
              : item.total > 0
              ? '${fmtBytes(item.received)} / ${fmtBytes(item.total)}${_extra()}'
              : '${fmtBytes(item.received)}${_extra()}',
          NX.cyan
        ),
      DlStatus.done => ('Mukammal • ${fmtBytes(item.total)}', NX.green),
      DlStatus.failed => ('Fail: ${item.error}', NX.red),
      DlStatus.cancelled => (item.paused ? 'Ruka hua (Pause) - Resume dabayein' : 'Cancel / ruka hua', NX.muted),
    };
    final status2 = item.held && item.status == DlStatus.queued ? 'Baad mein (Download Later) - ▶ se shuru karein' : status;

    final card = NxCard(
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 64,
                  height: 40,
                  child: item.thumbnail.isEmpty ? _ph() : NxThumb(item.thumbnail),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                    const SizedBox(height: 2),
                    Text('${Downloads.kind(item)} • ${item.quality}',
                        style: TextStyle(color: NX.muted, fontSize: 11.5)),
                    Text(status2,
                        maxLines: 6,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: color, fontSize: 11.5)),
                  ],
                ),
              ),
              _actions(context),
            ],
          ),
          // IDM jaisa: har hissa apni alag patti - parallel download nazar aaye
          if (item.active && !item.held && item.status == DlStatus.downloading && item.stage != 'merge' &&
              item.segNeed.length > 1 && item.segNeed.length == item.segGot.length) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Row(children: [
                for (var i = 0; i < item.segNeed.length; i++) ...[
                  if (i > 0) const SizedBox(width: 3),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        minHeight: 5,
                        value: item.segNeed[i] > 0 ? (item.segGot[i] / item.segNeed[i]).clamp(0.0, 1.0) : 0.0,
                        backgroundColor: NX.card2,
                      ),
                    ),
                  ),
                ],
              ]),
            ),
          ] else if (item.active && !item.held) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  minHeight: 4,
                  value: item.status == DlStatus.downloading ? item.progress : null,
                  backgroundColor: NX.card2,
                ),
              ),
            ),
          ],
        ],
      ),
    );
    // PC: dabane par IDM jaisi detail window (connections, Pause / Resume)
    if (!Platform.isWindows) return card;
    return InkWell(borderRadius: BorderRadius.circular(14), onTap: () => PcDialogs.showProgress(item), child: card);
  }

  Widget _ph() => Container(color: NX.card2, child: Icon(switch (Downloads.kind(item)) {
        'ZIP file' || 'RAR file' || '7Z file' => Icons.folder_zip_rounded,
        'Audio' => Icons.music_note_rounded,
        final k when k.toLowerCase().endsWith('file') => Icons.insert_drive_file_rounded,
        _ => Icons.movie_rounded,
      }, color: NX.muted, size: 20));

  Widget _actions(BuildContext context) {
    if (item.held && item.status == DlStatus.queued) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'Shuru karo',
          icon: Icon(Icons.play_arrow_rounded, color: NX.green),
          onPressed: () => Downloads.I.resume(item),
        ),
        IconButton(
          tooltip: 'Hatao',
          icon: Icon(Icons.close_rounded, color: NX.red),
          onPressed: () => Downloads.I.cancel(item),
        ),
      ]);
    }
    if (item.active) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'Pause',
          icon: Icon(Icons.pause_rounded, color: NX.cyan),
          onPressed: () => Downloads.I.pause(item),
        ),
        IconButton(
          tooltip: 'Cancel',
          icon: Icon(Icons.close_rounded, color: NX.red),
          onPressed: () => Downloads.I.cancel(item),
        ),
      ]);
    }
    if (item.paused) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'Resume (wahin se)',
          icon: Icon(Icons.play_arrow_rounded, color: NX.green),
          onPressed: () => Downloads.I.resume(item),
        ),
        IconButton(
          tooltip: 'Hatao',
          icon: Icon(Icons.delete_outline_rounded, color: NX.muted, size: 20),
          onPressed: () => askRemove(context, [item]),
        ),
      ]);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (item.status == DlStatus.done)
          IconButton(
            tooltip: 'Share (WhatsApp etc.)',
            icon: Icon(Icons.share_rounded, color: NX.cyan, size: 20),
            onPressed: () => shareItem(context, item),
          ),
        if (item.status == DlStatus.done && Platform.isWindows)
          IconButton(
            tooltip: 'Folder mein dikhao',
            icon: Icon(Icons.folder_open_rounded, color: NX.cyan, size: 20),
            onPressed: () => PcDialogs.openFolder(item.path),
          ),
        if (item.status == DlStatus.done)
          IconButton(
            tooltip: openLabel(item.path),
            icon: Icon(openIcon(item.path), color: NX.green),
            onPressed: () => openFile(context, item.path, item.title),
          )
        else
          IconButton(
            tooltip: 'Dobara',
            icon: Icon(Icons.refresh_rounded, color: NX.cyan),
            onPressed: () => Downloads.I.retry(item),
          ),
        PopupMenuButton<String>(
          icon: Icon(Icons.more_vert_rounded, color: NX.muted, size: 20),
          color: NX.card2,
          onSelected: (v) {
            if (v == 'remove') askRemove(context, [item]);
            if (v == 'other') openOutside(context, item.path);
            if (v == 'place') openPlace(context, item.path);
          },
          itemBuilder: (_) => [
            if (item.status == DlStatus.done && Platform.isAndroid) const PopupMenuItem(value: 'place', child: Text('File ki jagah kholo (folder)')),
            if (item.status == DlStatus.done) const PopupMenuItem(value: 'other', child: Text('Doosri app mein kholo')),
            const PopupMenuItem(value: 'remove', child: Text('Hatao...')),
          ],
        ),
      ],
    );
  }
}

/// File ke sath jane wali likhai: naam + NexGrab ki website
String shareText(String title) => '$title\n\nNexGrab se download ki: ${AppConfig.website}';

/// Downloaded file ko WhatsApp / Telegram / kisi bhi app par share karo.
Future<void> shareItem(BuildContext context, DownloadItem item) async {
  if (item.path.isEmpty || !File(item.path).existsSync()) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('File nahi mili (shayad delete ho gayi).')));
    return;
  }
  try {
    await Share.shareXFiles([XFile(item.path)], text: shareText(item.title));
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Share nahi ho saka: $e')));
    }
  }
}

/// Hatane se pehle poochta hai: sirf list se, ya phone se file bhi delete.
Future<void> askRemove(BuildContext context, List<DownloadItem> list) async {
  if (list.isEmpty) return;
  final hasFile = list.any((e) => e.status == DlStatus.done && e.path.isNotEmpty);
  // Namukammal downloads ka jo data aa chuka hai wo bhi mitega - saaf batao
  final part = list.where((e) => e.status != DlStatus.done && e.received > 0).fold(0, (a, e) => a + e.received);
  final choice = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: NX.card,
      title: Text(list.length == 1 ? 'Hatana hai?' : '${list.length} items hatane hain?'),
      content: Text((part > 0 ? 'Adhoora data (${fmtBytes(part)}) phone se mit jayega.\n\n' : '') + (hasFile
          ? 'Sirf NexGrab ki list se hatana hai, ya phone se file bhi delete karni hai?'
          : 'NexGrab ki list se hata dein?')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(c, 'list'), child: Text(hasFile ? 'Sirf list se' : 'Hata dein')),
        if (hasFile)
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: NX.red),
            onPressed: () => Navigator.pop(c, 'file'),
            child: const Text('File bhi delete'),
          ),
      ],
    ),
  );
  if (choice == null) return;
  for (final it in list) {
    await Downloads.I.remove(it, deleteFile: choice == 'file');
  }
}

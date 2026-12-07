import 'package:flutter/material.dart';
import 'dart:io';

import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../services/downloads.dart';
import '../theme.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Downloads.I,
      builder: (context, _) {
        final items = Downloads.I.items;
        if (items.isEmpty) {
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.download_for_offline_outlined, size: 56, color: NX.muted),
                SizedBox(height: 8),
                Text('Abhi koi download nahi', style: TextStyle(color: NX.muted)),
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
              return Row(
                children: [
                  Text('${items.length} files', style: const TextStyle(color: NX.muted, fontSize: 12)),
                  const Spacer(),
                  TextButton.icon(
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () => Downloads.I.clearFinished(),
                    icon: const Icon(Icons.cleaning_services_rounded, size: 16),
                    label: const Text('Clear list', style: TextStyle(fontSize: 12)),
                  ),
                ],
              );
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

  @override
  Widget build(BuildContext context) {
    final (String status, Color color) = switch (item.status) {
      DlStatus.queued => ('Line mein hai (baqi downloads ke baad)...', NX.muted),
      DlStatus.preparing => ('Tayyar ho raha hai...', NX.violet),
      DlStatus.downloading => (
          item.total > 0
              ? '${fmtBytes(item.received)} / ${fmtBytes(item.total)}'
              : fmtBytes(item.received),
          NX.cyan
        ),
      DlStatus.done => ('Mukammal • ${fmtBytes(item.total)}', NX.green),
      DlStatus.failed => ('Fail: ${item.error}', NX.red),
      DlStatus.cancelled => ('Cancel / ruka hua', NX.muted),
    };

    return NxCard(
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
                  child: item.thumbnail.isEmpty
                      ? _ph()
                      : Image.network(item.thumbnail, fit: BoxFit.cover, errorBuilder: (c, e, s) => _ph()),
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
                    Text('${item.platform} • ${item.quality}',
                        style: const TextStyle(color: NX.muted, fontSize: 11.5)),
                    Text(status,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: color, fontSize: 11.5)),
                  ],
                ),
              ),
              _actions(context),
            ],
          ),
          if (item.active) ...[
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
  }

  Widget _ph() => Container(color: NX.card2, child: const Icon(Icons.movie_rounded, color: NX.muted, size: 20));

  Widget _actions(BuildContext context) {
    if (item.active) {
      return IconButton(
        tooltip: 'Cancel',
        icon: const Icon(Icons.close_rounded, color: NX.red),
        onPressed: () => Downloads.I.cancel(item),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (item.status == DlStatus.done)
          IconButton(
            tooltip: 'Share (WhatsApp etc.)',
            icon: const Icon(Icons.share_rounded, color: NX.cyan, size: 20),
            onPressed: () => shareItem(context, item),
          ),
        if (item.status == DlStatus.done)
          IconButton(
            tooltip: 'Kholo',
            icon: const Icon(Icons.play_arrow_rounded, color: NX.green),
            onPressed: () async {
              final r = await OpenFilex.open(item.path);
              if (r.type != ResultType.done && context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text('File nahi khul saki: ${r.message}')));
              }
            },
          )
        else
          IconButton(
            tooltip: 'Dobara',
            icon: const Icon(Icons.refresh_rounded, color: NX.cyan),
            onPressed: () => Downloads.I.retry(item),
          ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert_rounded, color: NX.muted, size: 20),
          color: NX.card2,
          onSelected: (v) {
            if (v == 'remove') Downloads.I.remove(item);
            if (v == 'delete') Downloads.I.remove(item, deleteFile: true);
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'remove', child: Text('List se hatao')),
            if (item.status == DlStatus.done)
              const PopupMenuItem(value: 'delete', child: Text('File bhi delete karo')),
          ],
        ),
      ],
    );
  }
}

/// Downloaded file ko WhatsApp / Telegram / kisi bhi app par share karo.
Future<void> shareItem(BuildContext context, DownloadItem item) async {
  if (item.path.isEmpty || !File(item.path).existsSync()) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('File nahi mili (shayad delete ho gayi).')));
    return;
  }
  try {
    await Share.shareXFiles([XFile(item.path)], text: item.title);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Share nahi ho saka: $e')));
    }
  }
}

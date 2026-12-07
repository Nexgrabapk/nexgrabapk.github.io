import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../services/tor.dart';
import '../theme.dart';

/// Thumbnail: band sites (Tor) wali tasveer bhi, aur phone ki local file bhi.
class NxThumb extends StatefulWidget {
  final String src;
  final IconData icon;
  const NxThumb(this.src, {super.key, this.icon = Icons.movie_rounded});

  static final Map<String, Uint8List> _cache = {};

  /// Tasveer ke bytes (Tor on ho to Tor se). Na mile to null.
  static Future<Uint8List?> fetch(String url) async {
    if (_cache.containsKey(url)) return _cache[url];
    Future<Uint8List?> get(Dio d) async {
      final r = await d.get<List<int>>(url,
          options: Options(responseType: ResponseType.bytes, headers: {
            'User-Agent': 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/124 Mobile Safari/537.36',
            'Referer': '${Uri.parse(url).scheme}://${Uri.parse(url).host}/',
          }));
      final b = r.data;
      return (b == null || b.isEmpty) ? null : Uint8List.fromList(b);
    }

    Uint8List? b;
    final plain = Dio(BaseOptions(connectTimeout: const Duration(seconds: 12), receiveTimeout: const Duration(seconds: 20)));
    try {
      b = Tor.I.supported && Tor.I.isOn ? await get(Tor.I.dio(receiveTimeout: const Duration(seconds: 40))) : await get(plain);
    } catch (_) {}
    if (b == null && Tor.I.supported && !Tor.I.isOn) {
      // Mulk mein band site ki tasveer
      try {
        if (Tor.I.isStarting) await Tor.I.ensure(timeout: const Duration(seconds: 40));
        if (Tor.I.isOn) b = await get(Tor.I.dio(receiveTimeout: const Duration(seconds: 40)));
      } catch (_) {}
    }
    if (b != null) _cache[url] = b;
    return b;
  }

  @override
  State<NxThumb> createState() => _NxThumbState();
}

class _NxThumbState extends State<NxThumb> {
  Uint8List? _bytes;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(NxThumb old) {
    super.didUpdateWidget(old);
    if (old.src != widget.src) {
      _bytes = null;
      _failed = false;
      _load();
    }
  }

  bool get _isFile => widget.src.startsWith('/');

  Future<void> _load() async {
    if (widget.src.isEmpty || _isFile) return;
    final b = await NxThumb.fetch(widget.src);
    if (!mounted) return;
    setState(() {
      _bytes = b;
      _failed = b == null;
    });
  }

  Widget _ph() => Container(color: NX.card2, child: Icon(widget.icon, color: NX.muted, size: 20));

  @override
  Widget build(BuildContext context) {
    if (widget.src.isEmpty) return _ph();
    if (_isFile) {
      return Image.file(File(widget.src), fit: BoxFit.cover, errorBuilder: (a, b, c) => _ph());
    }
    if (_bytes != null) return Image.memory(_bytes!, fit: BoxFit.cover, errorBuilder: (a, b, c) => _ph());
    if (_failed) return _ph();
    return Container(color: NX.card2);
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/api.dart';
import '../services/downloads.dart';
import '../services/tor.dart';
import '../theme.dart';

/// NexGrab Browser: koi bhi site kholo, ⬇ se video download. Tor button se .onion bhi.
class BrowserScreen extends StatefulWidget {
  final void Function(String url) onGrab;
  const BrowserScreen({super.key, required this.onGrab});

  @override
  State<BrowserScreen> createState() => BrowserScreenState();
}

class BrowserScreenState extends State<BrowserScreen> {
  static const home = 'https://www.google.com';
  WebViewController? _c;
  final _addr = TextEditingController();
  final _focus = FocusNode();
  double _progress = 0;
  String _url = '';
  bool _canBack = false, _canFwd = false;
  bool _torBusy = false;

  @override
  void initState() {
    super.initState();
    if (!Platform.isAndroid) return;
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(NX.bg)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) => setState(() => _progress = p / 100),
        onPageStarted: (u) => _setUrl(u),
        onPageFinished: (u) async {
          _setUrl(u);
          _canBack = await _c!.canGoBack();
          _canFwd = await _c!.canGoForward();
          if (mounted) setState(() => _progress = 1);
        },
        onUrlChange: (ch) {
          if (ch.url != null) _setUrl(ch.url!);
        },
        onNavigationRequest: (r) {
          // Seedhi video / file link par click = download
          if (Api.isDirect(r.url)) {
            _offerDirect(r.url);
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
      ))
      ..loadRequest(Uri.parse(home));
  }

  void _setUrl(String u) {
    _url = u;
    if (!_focus.hasFocus) _addr.text = u;
    if (mounted) setState(() {});
  }

  /// Bahar se (Home ya share se) URL kholna.
  void open(String text) => _go(text);

  void _go(String text) {
    var t = text.trim();
    if (t.isEmpty || _c == null) return;
    final looksUrl = !t.contains(' ') && (t.contains('.') || t.startsWith('http'));
    if (!looksUrl) {
      t = 'https://duckduckgo.com/?q=${Uri.encodeQueryComponent(t)}';
    } else if (!t.startsWith('http://') && !t.startsWith('https://')) {
      t = (t.contains('.onion') ? 'http://' : 'https://') + t;
    }
    if (Api.isOnion(t) && !Tor.I.isOn) {
      _toast('.onion site ke liye pehle Tor 🧅 on karein');
      _toggleTor().then((_) {
        if (Tor.I.isOn) _c!.loadRequest(Uri.parse(t));
      });
      return;
    }
    _focus.unfocus();
    _c!.loadRequest(Uri.parse(t));
  }

  Future<void> _toggleTor() async {
    if (_torBusy) return;
    setState(() => _torBusy = true);
    try {
      if (Tor.I.webProxy) {
        await Tor.I.setWebProxy(false);
        _toast('Tor band - normal internet');
      } else {
        _toast('Tor start ho raha hai... (pehli dafa 30-60 second)');
        final ok = await Tor.I.ensure();
        if (!ok) {
          _toast('Tor start nahi ho saka, dobara try karein');
        } else if (await Tor.I.setWebProxy(true)) {
          _toast('🧅 Tor on - browser ab Tor se chal raha hai');
        } else {
          _toast('Is phone ka WebView Tor proxy support nahi karta. Chrome/WebView update karein.');
        }
      }
      await _c?.reload();
    } finally {
      if (mounted) setState(() => _torBusy = false);
    }
  }

  void _offerDirect(String url) {
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: NX.card,
        title: const Text('Yeh file download karein?'),
        content: Text(Uri.parse(url).pathSegments.isEmpty ? url : Uri.decodeComponent(Uri.parse(url).pathSegments.last),
            maxLines: 3, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Nahi')),
          FilledButton(
            onPressed: () {
              Navigator.pop(c);
              final info = Api.directInfo(url);
              Downloads.I.start(info, info.qualities.first);
              _toast('Download shuru - Downloads tab dekhein');
            },
            child: const Text('Download'),
          ),
        ],
      ),
    );
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 3)));
  }

  /// Back button: pehle browser mein peeche.
  Future<bool> goBack() async {
    if (_c != null && await _c!.canGoBack()) {
      await _c!.goBack();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    _addr.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_c == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('NexGrab Browser abhi sirf Android app mein hai.\nPC par apna browser + NexGrab extension use karein.',
              textAlign: TextAlign.center, style: TextStyle(color: NX.muted)),
        ),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
          child: Row(
            children: [
              _icon(Icons.arrow_back_rounded, _canBack ? () => _c!.goBack() : null),
              _icon(Icons.arrow_forward_rounded, _canFwd ? () => _c!.goForward() : null),
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: TextField(
                    controller: _addr,
                    focusNode: _focus,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    onSubmitted: _go,
                    onTap: () => _addr.selection = TextSelection(baseOffset: 0, extentOffset: _addr.text.length),
                    style: const TextStyle(fontSize: 13.5),
                    decoration: InputDecoration(
                      hintText: 'Search ya website likhein',
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      prefixIcon: Icon(
                        Tor.I.webProxy ? Icons.security_rounded : Icons.public_rounded,
                        size: 18,
                        color: Tor.I.webProxy ? NX.violet : NX.muted,
                      ),
                      prefixIconConstraints: const BoxConstraints(minWidth: 34),
                    ),
                  ),
                ),
              ),
              AnimatedBuilder(
                animation: Tor.I,
                builder: (_, _) => IconButton(
                  tooltip: 'Tor',
                  onPressed: _torBusy ? null : _toggleTor,
                  icon: _torBusy || Tor.I.isStarting
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, value: Tor.I.progress > 0 ? Tor.I.progress / 100 : null))
                      : Text('🧅',
                          style: TextStyle(fontSize: 20, color: Tor.I.webProxy ? null : Colors.white.withValues(alpha: 0.35))),
                ),
              ),
              _icon(Icons.refresh_rounded, () => _c!.reload()),
            ],
          ),
        ),
        if (_progress < 1) LinearProgressIndicator(value: _progress, minHeight: 2),
        Expanded(
          child: Stack(
            children: [
              WebViewWidget(controller: _c!),
              Positioned(
                right: 12,
                bottom: 12,
                child: FloatingActionButton.extended(
                  heroTag: 'grab',
                  backgroundColor: NX.cyan,
                  foregroundColor: Colors.black,
                  onPressed: _url.isEmpty ? null : () => widget.onGrab(_url),
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Download', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _icon(IconData i, VoidCallback? f) => IconButton(
        visualDensity: VisualDensity.compact,
        onPressed: f,
        icon: Icon(i, size: 22, color: f == null ? NX.muted.withValues(alpha: 0.4) : NX.text),
      );
}

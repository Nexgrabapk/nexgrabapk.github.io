import 'dart:io';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../services/bg.dart';
import '../services/settings.dart';
import '../theme.dart';

/// Login wali sites: user apna account ek dafa NexGrab mein connect kare,
/// phir login / 18+ / private (follow) wali videos usi account se aati hain.
class NxAccount {
  final String name, home, login, cookie;
  final IconData icon;
  const NxAccount(this.name, this.home, this.login, this.cookie, this.icon);
}

const nxAccounts = [
  NxAccount('Instagram', 'https://www.instagram.com/', 'https://www.instagram.com/accounts/login/', 'sessionid=',
      Icons.camera_alt_rounded),
  NxAccount('Facebook', 'https://www.facebook.com/', 'https://m.facebook.com/login/', 'c_user=', Icons.facebook_rounded),
  // YouTube "bot nahi ho / login" maange to apne Google account se
  NxAccount('YouTube', 'https://www.youtube.com/',
      'https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fwww.youtube.com%2F', 'SAPISID=',
      Icons.smart_display_rounded),
];

class Accounts {
  // Doosri sites jahan user ne khud login kiya (sirf site ka naam; password / cookie yahan nahi)
  static List<String> get sites => Settings.prefs.getStringList('loginSites') ?? const [];
  static List<NxAccount> get others => [for (final h in sites) site(h)];
  static NxAccount site(String host) => NxAccount(host, 'https://$host/', 'https://$host/', '', Icons.public_rounded);

  static Future<bool> connected(NxAccount a) async =>
      a.cookie.isEmpty ? sites.contains(a.name) : (await Bg.cookies(a.home)).contains(a.cookie);

  static Future<void> disconnect(NxAccount a) async {
    await Bg.clearCookies(a.home);
    if (a.cookie.isEmpty) await Settings.prefs.setStringList('loginSites', [...sites]..remove(a.name));
  }

  /// Kisi bhi doosri site ka login (jab site ne khud private / login kaha)
  static NxAccount? otherFor(String url) {
    if (forUrl(url) != null) return null;
    final h = (Uri.tryParse(url)?.host ?? '').toLowerCase().replaceFirst(RegExp(r'^(www|m)\.'), '');
    if (h.isEmpty || h == 'x.com' || h.contains('twitter.com')) return null; // X: kabhi account nahi
    return site(h);
  }

  /// Login screen kholo. true = connect ho gaya.
  static Future<bool> connect(BuildContext context, NxAccount a) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _LoginPage(a)));
    return ok == true;
  }

  /// Connected account kholo (khud band nahi hota): dekho login theek hai, verification to nahi maang raha
  static Future<void> open(BuildContext context, NxAccount a) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _LoginPage(a, check: true)));
  }

  /// Link kis account ka hai (Grab par "connect karo" button ke liye)
  static NxAccount? forUrl(String url) {
    final h = (Uri.tryParse(url)?.host ?? '').toLowerCase();
    if (h.contains('instagram.com')) return nxAccounts[0];
    if (h.contains('facebook.com') || h.contains('fb.watch')) return nxAccounts[1];
    // X / Twitter: login ki zaroorat nahi (public posts bina account)
    if (h.contains('youtube.com') || h == 'youtu.be') return nxAccounts[2];
    return null;
  }
}

class _LoginPage extends StatefulWidget {
  final NxAccount a;
  final bool check;
  const _LoginPage(this.a, {this.check = false});
  @override
  State<_LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<_LoginPage> {
  late final WebViewController _c;
  double _p = 0;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent('Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) '
          'Chrome/131.0.0.0 Mobile Safari/537.36')
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) => mounted ? setState(() => _p = p / 100) : null,
        onPageFinished: (_) => _check(),
        onUrlChange: (_) => Future.delayed(const Duration(milliseconds: 800), _check),
      ))
      ..loadRequest(Uri.parse(widget.check ? widget.a.home : widget.a.login));
    if (Platform.isAndroid && _c.platform is AndroidWebViewController) {
      // Login ke liye third-party cookies (Instagram/Facebook ka login inhi se chalta hai)
      try {
        final cm = WebViewCookieManager().platform;
        if (cm is AndroidWebViewCookieManager) {
          cm.setAcceptThirdPartyCookies(_c.platform as AndroidWebViewController, true);
        }
      } catch (_) {}
    }
  }

  Future<void> _check({bool manual = false}) async {
    if (_done) return;
    if (widget.a.cookie.isEmpty) {
      // Doosri site: login ka pata khud nahi chalta - user "Ho gaya" dabaye
      await Bg.flushCookies();
      if (!manual || widget.check) return;
      _done = true;
      final s = [...Accounts.sites];
      if (!s.contains(widget.a.name)) s.add(widget.a.name);
      await Settings.prefs.setStringList('loginSites', s);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${widget.a.name} connect ho gaya ✓')));
      Navigator.of(context).pop(true);
      return;
    }
    if (widget.check) {
      await Bg.flushCookies();
      return; // sirf dekhne ke liye khola - khud band na karo
    }
    await Bg.flushCookies(); // login foran save (app band / update par bhi rahe)
    if (await Accounts.connected(widget.a)) {
      _done = true;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${widget.a.name} connect ho gaya ✓')));
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NX.bg,
      appBar: AppBar(
        backgroundColor: NX.card,
        title: Text(widget.check ? '${widget.a.name} (login check)' : '${widget.a.name} connect karein',
            style: const TextStyle(fontSize: 16)),
        actions: [
          IconButton(onPressed: () => _c.reload(), icon: const Icon(Icons.refresh_rounded)),
          TextButton(onPressed: () => _check(manual: true), child: const Text('Ho gaya')),
        ],
        bottom: _p < 1
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(value: _p, minHeight: 2, color: NX.cyan, backgroundColor: NX.card))
            : null,
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: NX.card2,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: Text(
              widget.a.cookie.isEmpty
                  ? 'Apna account login karein, phir upar "Ho gaya" dabayein. Password sirf us site ke paas jata hai, '
                      'NexGrab ke paas nahi. Account sirf is site ki private videos par istemal hoga.'
                  : 'Apna account login karein. Password sirf us site ke paas jata hai, NexGrab ke paas nahi. '
                      'Login hote hi ye page khud band ho jayega.',
              style: TextStyle(fontSize: 11.5, color: NX.muted),
            ),
          ),
          Expanded(child: WebViewWidget(controller: _c)),
        ],
      ),
    );
  }
}

/// Settings mein "Accounts" card
class AccountsCard extends StatefulWidget {
  const AccountsCard({super.key});
  @override
  State<AccountsCard> createState() => _AccountsCardState();
}

class _AccountsCardState extends State<AccountsCard> {
  final Map<String, bool> _on = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    for (final a in [...nxAccounts, ...Accounts.others]) {
      _on[a.name] = await Accounts.connected(a);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return NxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Login / 18+ / private (jinhein aap follow karte hain) videos ke liye apna account ek dafa connect karein.',
              style: TextStyle(fontSize: 12, color: NX.muted)),
          for (final a in [...nxAccounts, ...Accounts.others])
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Icon(a.icon, color: NX.violet, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    // Connected par tap: account khol kar dekho (login / verification)
                    child: InkWell(
                      onTap: _on[a.name] == true ? () => Accounts.open(context, a) : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          _on[a.name] == true ? '${a.name}  •  Connected ✓  (kholo)' : a.name,
                          style: TextStyle(fontSize: 13.5, color: _on[a.name] == true ? NX.green : null),
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      if (_on[a.name] == true) {
                        await Accounts.disconnect(a);
                      } else {
                        await Accounts.connect(context, a);
                      }
                      await _load();
                    },
                    child: Text(_on[a.name] == true ? 'Hatao' : 'Connect'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

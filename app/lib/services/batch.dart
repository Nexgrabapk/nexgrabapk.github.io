import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';
import 'bg.dart';
import 'downloads.dart';
import 'settings.dart';
import 'ytdlp.dart';

enum RowState { idle, busy, ok, fail }

class BatchRow {
  String text;
  RowState state;
  String note; // naam ya wajah
  BatchRow([this.text = '', this.state = RowState.idle, this.note = '']);
  String get url => Batch.linksIn(text).firstOrNull ?? '';
}

/// Bahut se links ek saath: har row ek link. Kai ki details ek saath nikalti hain aur download line mein lag jata hai.
class Batch extends ChangeNotifier {
  Batch._();
  static final I = Batch._();

  final rows = <BatchRow>[];
  String want = 'best'; // best, 1080, 720, 480, 360, audio
  bool running = false;
  bool _stop = false;

  /// List se shuru hue downloads: 50 dafa "Download complete" window na khule
  static final started = <String>{};

  int count(RowState s) => rows.where((r) => r.state == s).length;
  int get left => rows.where((r) => r.url.isNotEmpty && r.state != RowState.ok).length;

  void load() {
    if (rows.isNotEmpty) return;
    for (final t in Settings.prefs.getStringList('batch') ?? const <String>[]) {
      rows.add(BatchRow(t));
    }
    want = Settings.prefs.getString('batchQ') ?? want;
    pad();
  }

  /// Neeche hamesha khaali rows rahein (Excel jaisa)
  void pad() {
    while (rows.length < 5 || rows.last.text.trim().isNotEmpty) {
      rows.add(BatchRow());
    }
  }

  void changed() {
    Settings.prefs.setStringList('batch', [
      for (final r in rows)
        if (r.url.isNotEmpty && r.state != RowState.ok) r.text
    ]);
    Settings.prefs.setString('batchQ', want);
    notifyListeners();
  }

  /// Links [at] row se neeche tak bharo (khaali rows pehle). Jo pehle se list mein hain wo dobara nahi. Kitne naye.
  int add(List<String> links, {int at = 0, Map<String, String> names = const {}}) {
    final have = {for (final r in rows) r.url};
    var i = at, n = 0;
    for (final l in links) {
      if (!have.add(l)) continue;
      while (i < rows.length && rows[i].text.trim().isNotEmpty) {
        i++;
      }
      if (i < rows.length) {
        rows[i] = BatchRow(l, RowState.idle, names[l] ?? '');
      } else {
        rows.add(BatchRow(l, RowState.idle, names[l] ?? ''));
      }
      n++;
    }
    pad();
    changed();
    return n;
  }

  void edit(BatchRow r, String t) {
    r.text = t;
    r.state = RowState.idle;
    r.note = '';
    pad();
    changed();
  }

  void remove(BatchRow r) {
    rows.remove(r);
    pad();
    changed();
  }

  void clear() {
    rows.clear();
    pad();
    changed();
  }

  void stop() {
    _stop = true;
    notifyListeners();
  }

  // Test ke liye badle ja sakte hain
  Future<VideoInfo> Function(String url) fetch = Api.fetchInfo;
  String Function(VideoInfo i, Quality q) begin = (i, q) => Downloads.I.start(i, q).id;
  int Function() busy = () => Downloads.I.items.where((d) => d.active && !d.held && started.contains(d.id)).length;

  /// Settings mein jitne "ek saath" hain utne links ki details ek saath nikalti hain (pehle ek ek kar ke: doosri tayyar
  /// hone tak pehli khatam ho jati thi). YouTube / Instagram waghera se ek waqt mein 2: zyada par wo "bot" keh kar rokte hain.
  Future<void> start() async {
    if (running) return;
    running = true;
    _stop = false;
    Downloads.many = true;
    Bg.hold(true); // doosri app kholne par bhi list chalti rahe
    notifyListeners();
    final tried = <BatchRow>{}, now = <BatchRow, String>{}; // now: jin ki details abhi nikal rahi hain -> site
    var blocks = 0;
    var ytWait = DateTime.fromMillisecondsSinceEpoch(0);
    bool todo(BatchRow r) => r.url.isNotEmpty && r.state != RowState.ok && !tried.contains(r);
    bool can(BatchRow r) {
      final site = Api.platformOf(r.url);
      if (Api.noTor(r.url) && now.values.where((s) => s == site).length >= 2) return false;
      if (site != 'YouTube') return true;
      // YouTube: chalti downloads se bas ek aage (saare videos ek dam poochne par wo rok deta hai)
      return DateTime.now().isAfter(ytWait) && busy() + now.values.where((s) => s == site).length <= Settings.maxParallel;
    }

    Future<void> one(BatchRow r) async {
      final url = r.url, name = r.note;
      bool gone() => r.url != url || !rows.contains(r); // is dauran badal diya / hata diya
      r.state = RowState.busy;
      notifyListeners();
      try {
        final info = await fetch(url);
        if (gone()) return;
        if (_stop) {
          r.state = RowState.idle;
          return;
        }
        final q = pick(info.qualities, want);
        started.add(begin(info, q));
        if (Api.platformOf(url) == 'YouTube') blocks = 0;
        r.state = RowState.ok;
        r.note = '${info.title} • ${q.label}';
      } catch (e) {
        if (gone()) return;
        if (YtDlp.isBotBlock(e)) {
          // Do ek saath roki gayin to ek hi ginti
          if (DateTime.now().isAfter(ytWait)) ytWait = DateTime.now().add(Duration(minutes: 3 * ++blocks));
          if (blocks <= 4) {
            // Baqi videos zaya karne ki jagah: ruko, phir isi video se aage
            r.state = RowState.idle;
            r.note = 'YouTube ne roka: ${blocks * 3} minute baad khud dobara';
            tried.remove(r);
            Future.delayed(ytWait.difference(DateTime.now()), () {
              if (r.note.startsWith('YouTube ne roka') && r.state == RowState.idle) r.note = name;
            });
            return;
          }
          _stop = true; // kai dafa ruk kar bhi mana: aaj ke liye bas, list mehfooz hai
        }
        r.state = RowState.fail;
        r.note = '$e'.replaceFirst('Exception: ', '').split('\n').first;
      }
    }

    try {
      while (true) {
        while (!_stop && now.length < Settings.maxParallel) {
          final r = rows.where((r) => todo(r) && can(r)).firstOrNull;
          if (r == null) break;
          tried.add(r);
          now[r] = Api.platformOf(r.url);
          unawaited(one(r).whenComplete(() {
            now.remove(r);
            changed();
          }));
        }
        if (now.isEmpty && (_stop || !rows.any(todo))) break;
        await Future.delayed(const Duration(milliseconds: 200));
      }
    } finally {
      running = false;
      Downloads.many = false;
      Bg.hold(false);
      changed();
    }
  }

  /// Chahi hui quality, na ho to us se neeche wali sab se behtar
  static Quality pick(List<Quality> qs, String want) {
    int h(Quality q) => int.tryParse(RegExp(r'(\d{3,4})p').firstMatch(q.label)?.group(1) ?? '') ?? 0;
    bool audio(Quality q) => q.id.endsWith('audio') || RegExp(r'mp3|audio', caseSensitive: false).hasMatch(q.label);
    if (want == 'audio') return qs.where(audio).firstOrNull ?? qs.first;
    final max = int.tryParse(want);
    if (max != null) {
      final v = qs.where((q) => !audio(q) && h(q) > 0).toList()..sort((a, b) => h(b).compareTo(h(a)));
      if (v.isNotEmpty) return v.where((q) => h(q) <= max).firstOrNull ?? v.last;
    }
    return qs.first;
  }

  /// Text mein se saare links, tarteeb se, dohraye baghair
  static List<String> linksIn(String t) => {
        for (final m in RegExp(r'https?://[^\s<>"]+').allMatches(t)) m.group(0)!.replaceFirst(RegExp(r'[,;)\]]+$'), '')
      }.toList();

  /// Excel (.xlsx), CSV ya text file ke links
  static List<String> linksInFile(String name, List<int> bytes) {
    final n = name.toLowerCase();
    if (bytes.length > 3 && bytes[0] == 0x50 && bytes[1] == 0x4b) return _xlsx(bytes);
    if (n.endsWith('.xls') || (bytes.length > 3 && bytes[0] == 0xd0 && bytes[1] == 0xcf)) {
      throw Exception('Ye purani Excel (.xls) file hai. Excel mein "Save As" se .xlsx ya .csv bana kar dein.');
    }
    var t = utf8.decode(bytes, allowMalformed: true);
    if (bytes.length > 2 && bytes[0] == 0xff && bytes[1] == 0xfe) t = t.replaceAll('\u0000', '');
    if (n.endsWith('.csv')) t = _cells(t).join('\n');
    return linksIn(t);
  }

  // CSV: , ; ya tab par khaane alag, "quotes" ke andar nahi
  static List<String> _cells(String t) {
    final out = <String>[];
    var b = StringBuffer(), q = false;
    for (final c in t.split('')) {
      if (c == '"') {
        q = !q;
      } else if (!q && (c == ',' || c == ';' || c == '\t' || c == '\n' || c == '\r')) {
        out.add(b.toString());
        b = StringBuffer();
      } else {
        b.write(c);
      }
    }
    out.add(b.toString());
    return out;
  }

  static List<String> _xlsx(List<int> bytes) {
    final z = ZipDecoder().decodeBytes(bytes);
    String un(String s) => s
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&');
    String read(String f) {
      final x = z.files.where((e) => e.name == f).firstOrNull;
      return x == null ? '' : utf8.decode(x.content as List<int>, allowMalformed: true);
    }

    final tag = RegExp(r'<t(?:\s[^>]*)?>([^<]*)</t>');
    String texts(String s) => [for (final m in tag.allMatches(s)) un(m.group(1)!)].join();
    final shared = [
      for (final m in RegExp(r'<si>([\s\S]*?)</si>').allMatches(read('xl/sharedStrings.xml'))) texts(m.group(1)!)
    ];
    final sheets = z.files.map((e) => e.name).where((n) => RegExp(r'^xl/worksheets/[^/]+\.xml$').hasMatch(n)).toList()
      ..sort((a, b) => a.length != b.length ? a.length.compareTo(b.length) : a.compareTo(b));
    final out = <String>{};
    for (final s in sheets) {
      final x = read(s);
      for (final m in RegExp(r'<c\s([^>]*?)(?:/>|>([\s\S]*?)</c>)').allMatches(x)) {
        final body = m.group(2) ?? '';
        final v = RegExp(r'<v>([^<]*)</v>').firstMatch(body)?.group(1) ?? '';
        final i = int.tryParse(v);
        out.addAll(linksIn(m.group(1)!.contains('t="s"') && i != null && i < shared.length ? shared[i] : '${un(v)} ${texts(body)}'));
      }
      // Naam ke peeche chhupa hyperlink ("Video 1" par click)
      final rel = read(s.replaceFirst('worksheets/', 'worksheets/_rels/').replaceFirst(RegExp(r'\.xml$'), '.xml.rels'));
      for (final m in RegExp(r'<Relationship\s[^>]*>').allMatches(rel)) {
        final r = m.group(0)!;
        if (r.contains('/hyperlink"')) out.addAll(linksIn(un(RegExp(r'Target="([^"]*)"').firstMatch(r)?.group(1) ?? '')));
      }
    }
    return out.toList();
  }
}

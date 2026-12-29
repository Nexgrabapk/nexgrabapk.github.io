import 'dart:async';
import 'dart:math';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../desktop/win_ghost.dart';
import 'api.dart';
import 'archive_files.dart' show ArchiveFiles;
import 'bg.dart';
import 'big_file.dart';
import 'leftovers.dart';
import 'limiter.dart';
import 'local_extract.dart';
import 'seg_fetch.dart';
import 'seg_plan.dart';
import 'captures.dart';
import 'settings.dart';
import 'page_find.dart';
import 'tk_web.dart';
import 'tor.dart';
import 'x_post.dart';
import 'ytdlp.dart';
import 'ytdlp_desktop.dart';

enum DlStatus { queued, preparing, downloading, done, failed, cancelled }

/// Phone ki jagah khatam hone wali hai
class _NoSpace implements Exception {
  const _NoSpace();
}

/// Windows Explorer "/" wala path nahi samajhta: Documents khol deta hai
String fixPath(String p, {bool? win}) => (win ?? Platform.isWindows) ? p.replaceAll('/', r'\') : p;

class DownloadItem {
  final String id;
  final String url;
  String title;
  String thumbnail;
  final String platform;
  String quality;
  DlStatus status;
  int received;
  int total;
  String path;
  String error;
  final int createdAt;
  CancelToken? token;

  DownloadItem({
    required this.id,
    required this.url,
    required this.title,
    required this.thumbnail,
    required this.platform,
    required this.quality,
    this.status = DlStatus.preparing,
    this.received = 0,
    this.total = 0,
    this.path = '',
    this.error = '',
    required this.createdAt,
  });

  double? get progress => pct ?? (total > 0 ? (received / total).clamp(0.0, 1.0) : null);
  bool get active =>
      status == DlStatus.queued || status == DlStatus.preparing || status == DlStatus.downloading;
  bool get running => status == DlStatus.preparing || status == DlStatus.downloading;
  String qid = 'best';
  /// yt-dlp downloads ka percent (0-1)
  double? pct;
  /// 'convert' jab H.264 mein badal rahi ho
  String stage = '';
  /// Kitne hisson (connections) mein ek saath aa rahi hai, aur speed (bytes/second)
  int parts = 1;
  int speed = 0;
  /// YouTube ki apni stream par shift ho chuka (dobara na ho)
  bool ytAlt = false;
  int _sr = 0;
  DateTime? _st;
  /// Khud dobara koshish kyun ho rahi hai (screen par asal wajah - "rabta toota" se kuch pata nahi chalta tha)
  String why = '';
  String capWhy = ''; // baqi connections kyun ruke (server ka asal jawab)
  // Asli raftaar app saamne [0] aur peeche [1]: bytes aur milliseconds
  final sideB = [0, 0], sideMs = [0, 0];
  final _avg = <(DateTime, int)>[]; // pichle 30 sec: "kitna waqt baqi" ek pal ki susti se 9 ghante na ban jaye

  int side(int i) => sideMs[i] < 1000 ? 0 : sideB[i] * 1000 ~/ sideMs[i];

  /// Pichle 30 second ki ausat raftaar
  int get steady {
    if (_avg.length < 2) return speed;
    final ms = _avg.last.$1.difference(_avg.first.$1).inMilliseconds;
    return ms < 3000 ? speed : (_avg.last.$2 - _avg.first.$2) * 1000 ~/ ms;
  }

  /// Speed limiter (PC): user ki had KB/s mein
  bool limitOn = false;
  int limitKb = 500;
  final throttle = Throttle();
  Future<void> _gate(int n) => throttle.take(n, stop: () => token?.isCancelled ?? false);

  bool single = false; // server kai connections kaat deta hai: ek hi se lo
  bool recheck = false; // pichli dafa storage ka masla tha: aaya hua data jaanch lo
  /// Net tootne par khud dobara koshish (max 3, Tor par 6)
  int tries = 0;
  DateTime? retryAt;
  bool get isYtdlp => qid.startsWith('ytdlp');

  /// Chrome mein chalti YouTube video ka data (cap:720, cap:0 = MP3)
  bool get isCap => qid.startsWith('cap:');

  /// IDM jaisa: user ka chuna hua folder / file naam (khali = apne aap)
  String dir = '';
  String fileName = '';
  /// "Download Later": list mein hai magar khud shuru nahi hoga
  bool held = false;
  /// Band site ka link ek dafa page se naya laaya ja chuka (dobara loop na ho)
  bool linkRefreshed = false;
  /// Pause: hisse (parts) mehfooz, Resume par wahin se
  bool paused = false;
  /// Har connection ka hissa: kitna aaya / kitna chahiye (IDM ki patti)
  List<int> segGot = const [];
  List<int> segNeed = const [];
  /// Site ke cookies / referer: app band ho kar khule to bhi resume ho (mukammal hote hi hata diye jate hain)
  Map<String, String> headers = const {};
  /// Tor se ja raha tha: app khulne par khud seedhe net se shuru na ho
  bool viaTor = false;
  /// Kitni dafa app ke dobara khulne par khud shuru hua (aage barhe to zero)
  int revived = 0;
  /// Server range (resume) deta hai?
  bool resumable = false;

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'title': title,
        'thumbnail': thumbnail,
        'platform': platform,
        'quality': quality,
        'status': status.name,
        'received': received,
        'total': total,
        'path': path,
        'error': error,
        'createdAt': createdAt,
        'qid': qid,
        'dir': dir,
        'fileName': fileName,
        'held': held,
        'paused': paused,
        if (viaTor) 'viaTor': true,
        if (revived > 0) 'revived': revived,
        if (limitOn) 'limitOn': true,
        if (limitKb != 500) 'limitKb': limitKb,
        if (status != DlStatus.done && headers.isNotEmpty) 'headers': headers,
      };

  static DownloadItem fromJson(Map<String, dynamic> j) {
    var st = DlStatus.values.firstWhere(
      (s) => s.name == j['status'],
      orElse: () => DlStatus.failed,
    );
    // App band hone par jo download beech mein tha, woh ab ruk chuka hai.
    // Phone ne app maar di thi: Android par khud wahin se dobara. PC par (aur Tor wale) Resume button ke saath rukay rahein.
    final cut = st == DlStatus.queued || st == DlStatus.preparing || st == DlStatus.downloading;
    final revived = ((j['revived'] ?? 0) as num).toInt() + (cut ? 1 : 0);
    final auto = cut && Platform.isAndroid && j['viaTor'] != true && revived <= 20;
    if (cut) st = auto || j['held'] == true ? DlStatus.queued : DlStatus.cancelled;
    return DownloadItem(
      id: j['id'] ?? '',
      url: j['url'] ?? '',
      title: j['title'] ?? '',
      thumbnail: j['thumbnail'] ?? '',
      platform: j['platform'] ?? '',
      quality: j['quality'] ?? '',
      status: st,
      received: j['received'] ?? 0,
      total: j['total'] ?? 0,
      path: fixPath(j['path'] ?? ''),
      error: j['error'] ?? '',
      createdAt: j['createdAt'] ?? 0,
    )
      ..qid = (j['qid'] ?? 'best').toString()
      ..dir = (j['dir'] ?? '').toString()
      ..fileName = (j['fileName'] ?? '').toString()
      ..held = j['held'] == true
      ..viaTor = j['viaTor'] == true
      ..revived = revived
      ..limitOn = j['limitOn'] == true
      ..limitKb = ((j['limitKb'] ?? 500) as num).toInt()
      ..throttle.user = j['limitOn'] == true ? ((j['limitKb'] ?? 500) as num).toInt() * 1024 : 0
      ..headers = {for (final e in ((j['headers'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'}
      ..paused = j['paused'] == true || (cut && !auto && j['held'] != true);
  }
}

class Downloads extends ChangeNotifier {
  /// Browser se aaye link ke cookies / referer (IDM jaisa)
  static final Map<String, Map<String, String>> extraHeaders = {};
  Downloads._();
  static final Downloads I = Downloads._();

  final List<DownloadItem> items = [];
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 30),
    // Server pehle video tayyar karta hai, is liye lamba intezar.
    receiveTimeout: const Duration(minutes: 15),
    headers: {'User-Agent': 'NexGrab-Android'},
  ));
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  // "Download Later" wale ginti mein nahi (warna notification / service bila wajah chalti rehti)
  int get activeCount => items.where((e) => e.active && !e.held).length;
  int get runningCount => items.where((e) => e.running).length;

  Future<void> load() async {
    final raw = Settings.prefs.getString('history');
    if (raw == null) return;
    try {
      final list = jsonDecode(raw) as List;
      items
        ..clear()
        ..addAll(list.map((e) => DownloadItem.fromJson(Map<String, dynamic>.from(e))));
    } catch (_) {}
    notifyListeners();
    if (activeCount > 0) {
      _pump();
      _save();
    } else {
      Bg.idle(); // phone ne service dobara chalai magar kaam kuch nahi: band
    }
  }

  Future<void> _save() async {
    final list = items.take(200).map((e) => e.toJson()).toList();
    await Settings.prefs.setString('history', jsonEncode(list));
  }

  void _changed({bool force = true}) {
    final now = DateTime.now();
    for (final it in items) {
      if (it.status != DlStatus.downloading) {
        it.speed = 0;
        it._avg.clear();
        it._st = null;
        continue;
      }
      if (it._st == null) {
        it._st = now;
        it._sr = it.received;
      } else {
        final ms = now.difference(it._st!).inMilliseconds;
        if (ms >= 1000) {
          it.speed = ((it.received - it._sr) * 1000 / ms).round().clamp(0, 1 << 40);
          final i = Bg.front ? 0 : 1;
          it.sideB[i] += max(0, it.received - it._sr);
          it.sideMs[i] += ms;
          it._avg.add((now, it.received));
          while (it._avg.length > 2 && now.difference(it._avg.first.$1).inSeconds > 30) {
            it._avg.removeAt(0);
          }
          it._st = now;
          it._sr = it.received;
        }
      }
    }
    if (force || now.difference(_lastNotify).inMilliseconds > 400) {
      _lastNotify = now;
      notifyListeners();
      _notify();
    }
  }

  /// Download hone ke baad apni thumbnail: image ho to wohi, video ho to us ka frame.
  Future<void> _localThumb(DownloadItem item) async {
    try {
      final p = item.path.toLowerCase();
      if (RegExp(r'\.(jpg|jpeg|png|webp|gif)$').hasMatch(p)) {
        item.thumbnail = item.path;
        return;
      }
      if (!RegExp('\\.(${PageFind.exts})\$').hasMatch(p)) return;
      final dir = await getTemporaryDirectory();
      final out = '${dir.path}/thumb_${item.id}.jpg';
      final ok = await Bg.thumb(item.path, out);
      if (ok) item.thumbnail = out;
    } catch (_) {}
  }

  /// Notification mein progress bar
  void _notify() {
    final run = items.where((e) => e.running).toList();
    if (run.isEmpty) {
      Bg.update(activeCount);
      return;
    }
    final ps = run.map((e) => e.progress).whereType<double>().toList();
    final pct = ps.isEmpty ? -1 : (ps.reduce((a, b) => a + b) / ps.length * 100).round();
    var t = run.first.title;
    if (t.length > 40) t = '${t.substring(0, 40)}...';
    Bg.update(activeCount, title: t, progress: pct);
  }

  static Future<Directory>? _dirBusy;

  /// Files ka folder. Ek waqt mein ek hi jaanch: do jaanchein takra jayen to file chhupe folder mein chali jati thi.
  static Future<Directory> saveDir() => _dirBusy ??= _findDir().whenComplete(() => _dirBusy = null);

  static Future<Directory> _findDir() async {
    if (Platform.isAndroid) {
      try {
        if ((await Permission.storage.status).isDenied) {
          await Permission.storage.request();
        }
      } catch (_) {}
      final d = Directory('/storage/emulated/0/Download/NexGrab');
      try {
        if (!await d.exists()) await d.create(recursive: true);
        final probe = File('${d.path}/.nx');
        await probe.writeAsString('1');
        try {
          await probe.delete();
        } catch (_) {} // likha ja saka = folder theek hai
        return d;
      } catch (_) {
        final ext = await getExternalStorageDirectory();
        final f = Directory('${(ext ?? await getApplicationDocumentsDirectory()).path}/NexGrab');
        if (!await f.exists()) await f.create(recursive: true);
        return f;
      }
    }
    Directory? base;
    try {
      base = await getDownloadsDirectory();
    } catch (_) {}
    base ??= await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}${Platform.pathSeparator}NexGrab');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static String _clean(String s) {
    var t = Api.whole(s).replaceAll(RegExp(r'[\\/:*?"<>|\n\r\t]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length > 90) t = Api.whole(t.substring(0, 90)).trim();
    return t.isEmpty ? 'NexGrab_${DateTime.now().millisecondsSinceEpoch}' : t;
  }

  static String? _nameFromHeaders(Headers h) {
    final cd = h.value('content-disposition');
    if (cd == null) return null;
    final star = RegExp(r"filename\*\s*=\s*(?:UTF-8|utf-8)''([^;]+)").firstMatch(cd);
    if (star != null) {
      try {
        return Uri.decodeComponent(star.group(1)!.trim());
      } catch (_) {}
    }
    final plain = RegExp(r'filename\s*=\s*"?([^";]+)"?').firstMatch(cd);
    return plain?.group(1)?.trim();
  }

  static String? _extFromType(String? ct) {
    if (ct == null) return null;
    final t = ct.split(';').first.trim().toLowerCase();
    const map = {
      'image/jpeg': '.jpg', 'image/png': '.png', 'image/webp': '.webp', 'image/gif': '.gif',
      'video/mp4': '.mp4', 'video/webm': '.webm', 'video/quicktime': '.mov', 'audio/mpeg': '.mp3',
      'audio/mp4': '.m4a', 'application/pdf': '.pdf', 'application/zip': '.zip',
      'application/vnd.android.package-archive': '.apk', 'image/svg+xml': '.svg', 'image/avif': '.avif',
      'video/x-matroska': '.mkv', 'video/mp2t': '.ts', 'video/x-flv': '.flv', 'video/x-ms-wmv': '.wmv', 'video/x-ms-asf': '.asf',
      'video/mpeg': '.mpg', 'video/ogg': '.ogv', 'video/avi': '.avi', 'video/x-m4v': '.m4v', 'video/3gpp': '.3gp', 'video/x-msvideo': '.avi', 'audio/ogg': '.ogg',
      'audio/wav': '.wav', 'audio/x-wav': '.wav', 'audio/aac': '.aac', 'audio/flac': '.flac',
      'application/x-rar-compressed': '.rar', 'application/vnd.rar': '.rar', 'application/x-7z-compressed': '.7z',
      'application/msword': '.doc', 'application/vnd.ms-excel': '.xls', 'text/plain': '.txt', 'text/csv': '.csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document': '.docx',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': '.xlsx',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation': '.pptx',
      'application/x-msdownload': '.exe', 'application/epub+zip': '.epub', 'application/x-iso9660-image': '.iso',
    };
    return map[t];
  }

  /// Archive ke andar wale naam se mehfooz naam (extension rahe)
  static String safeName(String n) {
    final x = RegExp(r'\.[A-Za-z0-9]{1,5}$').firstMatch(n)?.group(0) ?? '';
    return '${_clean(n.substring(0, n.length - x.length))}$x';
  }

  static String uniquePath(String dir, String name) => _uniquePath(dir, name);

  static String _uniquePath(String dir0, String name, {Set<String> taken = const {}}) {
    final dir = fixPath(dir0), sep = Platform.pathSeparator;
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    var p = '$dir$sep$base$ext';
    var i = 1;
    while (taken.contains(p) || File(p).existsSync()) {
      p = '$dir$sep$base ($i)$ext';
      i++;
    }
    return p;
  }

  /// Download khatam (PC: "Download complete" window)
  static void Function(DownloadItem item)? onDone;

  static int _id = 0;

  /// Hamesha alag: ek hi lamhe mein do shuru hon to pehle dono ka number ek ho jata tha (naam aur hisse takrate thay)
  static String newId() => '${_id = max(DateTime.now().microsecondsSinceEpoch, _id + 1)}';

  DownloadItem start(VideoInfo info, Quality q, {String dir = '', String name = '', bool later = false}) {
    final item = DownloadItem(
      id: newId(),
      url: info.url,
      title: Api.whole(info.title).trim().isEmpty ? '${info.platform} video' : Api.whole(info.title).trim(),
      thumbnail: info.thumbnail,
      platform: info.platform,
      quality: q.label,
      status: DlStatus.queued,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    )
      ..qid = q.id
      ..dir = dir
      ..fileName = name
      ..held = later;
    items.insert(0, item);
    _pump();
    _save();
    return item;
  }

  /// IDM Pause: hisse mehfooz rehte hain
  void pause(DownloadItem item) {
    if (!item.active) return;
    item.paused = true;
    if (item.status == DlStatus.queued) {
      item.status = DlStatus.cancelled;
      _changed();
      _save();
      return;
    }
    if (item.isYtdlp) {
      item.status = DlStatus.cancelled;
      YtDlp.cancel(item.id);
      _changed();
      return;
    }
    item.token?.cancel('pause');
  }

  /// Pause / Later / ruka hua -> wahin se shuru
  void resume(DownloadItem item) {
    if (item.active && !item.held) return;
    item.paused = false;
    item.held = false;
    if (item.error.startsWith('Storage')) item.recheck = true;
    item.error = '';
    item.tries = 0;
    item.retryAt = null;
    item.status = DlStatus.queued;
    _pump();
    _save();
  }

  void retry(DownloadItem old) {
    // Adhoora data mojood hai: wahi entry wahin se (nayi entry zero se / doosre naam se shuru ho sakti thi)
    if (old.path.isNotEmpty && File('${old.path}.parts').existsSync()) return resume(old);
    if (old.isCap) return resume(old); // Chrome wala: YouTube ka page dobara khulega
    // X, Instagram, Telegram, TikTok: video isi app ne khud nikali thi. Naya link bhi wahin se lao;
    // yt-dlp in par login maangta hai (X ki 18+ post waghera)
    if (own(old.url) && (old.quality.endsWith('(phone)') || old.quality.endsWith('(original)') || PageFind.isSnap(old.url))) {
      _fresh(old);
      return;
    }
    // Phone wale links expire ho jate hain - retry par server se
    var qid = old.qid.startsWith(LocalExtract.directPrefix) || old.qid.isEmpty
        ? _qualityIdFromLabel(old.quality)
        : old.qid;
    // Android: retry phone ke yt-dlp se (server ki zaroorat nahi)
    if (YtDlp.supported && !qid.startsWith('ytdlp') && qid != 'original') qid = 'ytdlp:$qid';
    items.remove(old);
    final info = VideoInfo(
      url: old.url,
      title: old.title,
      thumbnail: old.thumbnail,
      uploader: '',
      duration: '',
      platform: old.platform,
      qualities: const [],
    );
    final it = start(info, Quality(qid, old.quality));
    if (old.limitOn) setLimit(it, true, old.limitKb);
  }

  static bool own(String u) => LocalExtract.isX(u) || LocalExtract.isInstagram(u) || LocalExtract.isTelegram(u) || TkWeb.isTikTok(u) || PageFind.isSnap(u);

  /// Post dobara parhne ka raasta (test mein badla ja sakta hai)
  static Future<VideoInfo?> Function(String url) again = LocalExtract.tryInfo;

  /// Naye links mein se wahi cheez: pehle bilkul wahi naam, warna usi number ki video / photo, warna pehli video
  static Quality? sameOf(List<Quality> qs, String label) {
    final d = qs.where((q) => q.id.startsWith(LocalExtract.directPrefix)).toList();
    final kind = label.split(' - ').first;
    return d.where((q) => q.label == label).firstOrNull ??
        d.where((q) => q.label.split(' - ').first == kind).firstOrNull ??
        (label.startsWith('Photo') ? null : d.where((q) => !q.label.startsWith('Photo') && !q.label.startsWith('Audio')).firstOrNull);
  }

  /// Post dobara parh kar naya seedha link, phir usi entry mein download
  Future<void> _fresh(DownloadItem item) async {
    if (item.active) return;
    item.status = DlStatus.preparing;
    item.error = '';
    item.paused = false;
    item.tries = 0;
    item.token = null;
    _changed();
    var err = '';
    Quality? q;
    try {
      final i = await (PageFind.isSnap(item.url) ? Api.fetchInfo : again)(item.url).timeout(const Duration(seconds: 90));
      if (i != null) q = sameOf(i.qualities, item.quality);
    } catch (e) {
      err = e is ApiException ? e.message : reason(e);
    }
    if (item.status != DlStatus.preparing || !items.contains(item)) return; // is dauran user ne hata / rok di
    if (q != null) {
      item.qid = q.id;
      item.received = item.total = 0;
      item.pct = null;
      item.status = DlStatus.queued;
      _pump();
    } else {
      item.status = DlStatus.failed;
      item.error = err.isNotEmpty ? err : 'Is post se video ka naya link nahi mila${LocalExtract.isX(item.url) && XPost.lastWhy.isNotEmpty ? ' (${XPost.lastWhy})' : ''}. Post hata di gayi ho sakti hai, ya thori der baad dobara try karein.';
      _changed();
    }
    await _save();
  }

  /// Is file ki had: foran asar (yt-dlp wali ko wahin se dobara chalana parta hai)
  void setLimit(DownloadItem it, bool on, int kb) {
    kb = kb.clamp(20, 1 << 20);
    final same = it.limitOn == on && (it.limitKb == kb || !on);
    it.limitOn = on;
    it.limitKb = kb;
    it.throttle.user = on ? kb * 1024 : 0;
    _save();
    _changed();
    if (!same && it.isYtdlp && it.running && it.stage != 'convert') {
      pause(it);
      Future.delayed(const Duration(seconds: 2), () {
        if (it.paused) resume(it);
      });
    }
  }

  final _bal = Balancer();
  final _balGot = <String, int>{};

  /// Har second sab chalti files ki raftaar barabar karo. Phone par app peeche ho to nahi: wahan ghariyan sust chalti hain
  void balance() {
    final run = items.where((e) => e.status == DlStatus.downloading).toList();
    if (!Settings.balancer || (Platform.isAndroid && !Bg.front)) {
      _balGot.clear();
      for (final e in run) {
        e.throttle.fair = 0;
      }
      return;
    }
    final now = {for (final e in run) e.id: max(0, e.received - (_balGot[e.id] ?? e.received))};
    _balGot
      ..clear()
      ..addAll({for (final e in run) e.id: e.received});
    final lim = _bal.tick(now, fixed: {for (final e in run) if (e.limitOn || e.isYtdlp) e.id});
    for (final e in run) {
      e.throttle.fair = lim[e.id] ?? 0;
    }
  }

  String _qualityIdFromLabel(String label) {
    final l = label.toLowerCase();
    if (l.contains('original')) return 'original';
    if (l.contains('mp3') || l.contains('audio')) return 'audio';
    final m = RegExp(r'(\d{3,4})p').firstMatch(l);
    return m?.group(1) ?? 'best';
  }

  /// Tor se jane wala download (band sites / .onion). Social sites kabhi Tor par nahi.
  bool _torItem(DownloadItem e) =>
      !Api.noTor(e.url) && (Tor.I.isOn || e.qid.startsWith('ytdlp-tor:') || Api.isOnion(e.url));

  /// Settings mein ginti barhi: khari hui downloads foran
  void refill() => _pump();

  /// Links wali list chal rahi hai: aur downloads aane wale hain
  static bool many = false;

  /// yt-dlp ke connections: kai files ek saath hon to baant do, warna pehli wali saara net le leti hai
  static int ytConns(int all, int files) => files < 2 ? all : max(min(4, all), all ~/ files);

  final _names = <String, String>{}; // id -> chuna hua naam (file banne se pehle bhi)

  /// Queue: ek waqt mein [Settings.maxParallel] downloads.
  void _pump() {
    final max = Settings.maxParallel;
    final now = DateTime.now();
    final waiting = items.reversed
        .where((e) => e.status == DlStatus.queued && !e.held && (e.retryAt == null || !e.retryAt!.isAfter(now)))
        .toList();
    // Tor par ek waqt mein ek: kai downloads ek hi Tor raaste se jayein to site rok deti hai (0% par atakna)
    var torBusy = items.any((e) => (e.status == DlStatus.preparing || e.status == DlStatus.downloading) && _torItem(e));
    for (final it in waiting) {
      if (runningCount >= max) break;
      if (_torItem(it)) {
        if (torBusy) continue;
        torBusy = true;
      }
      it.status = DlStatus.preparing;
      _run(it);
    }
    _changed();
  }

  Dio _dioFor(String url) {
    final viaTor = Tor.I.supported && (Api.isOnion(url) || (Tor.I.isOn && !Api.noTor(url)));
    return viaTor ? Tor.I.dio() : _dio;
  }

  Future<void> _run(DownloadItem item) async {
    item.token = CancelToken();
    final qid = item.qid;
    if (item.isYtdlp) return _runYtdlp(item);
    if (item.isCap) return _runCapture(item);
    try {
      var dir = await saveDir();
      if (item.dir.isNotEmpty) {
        try {
          final d = Directory(item.dir);
          if (!await d.exists()) await d.create(recursive: true);
          dir = d;
        } catch (_) {}
      }
      final url = Api.downloadUrl(item.url, qid);
      final local = qid.startsWith(LocalExtract.directPrefix);
      final direct = url == item.url || local;
      if (Api.isOnion(url) && direct) {
        item.error = '';
        final ok = await Tor.I.ensure();
        if (!ok) throw Exception('Tor start nahi ho saka. Settings mein Tor on kar ke dobara try karein.');
      }
      final dio = _dioFor(url);
      item.viaTor = !identical(dio, _dio);
      if (extraHeaders[url] != null) item.headers = extraHeaders[url]!;
      final pg = Uri.tryParse(item.url);
      final hdr = <String, String>{
        if (local) 'User-Agent': 'Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
        if (local && pg != null && pg.hasScheme) 'Referer': '${pg.scheme}://${pg.host}/',
        ...item.headers, // site ki apni zaroorat (jaise TikTok) sab se upar
      };
      String fallbackExt = qid == 'audio' ? '.mp3' : '.mp4';
      if (local) {
        final rest = qid.substring(LocalExtract.directPrefix.length);
        final ext = rest.split('|').first;
        fallbackExt = '.${ext == 'm4a' ? 'm4a' : ext}';
      } else if (direct) {
        final p = Uri.parse(item.url).path;
        final dot = p.lastIndexOf('.');
        if (dot > 0 && p.length - dot <= 6) fallbackExt = p.substring(dot);
      }
      String nameFor(Headers? h) {
        // Asli naam: server/website ka diya hua (Content-Disposition), warna page/URL wala.
        final typed = h == null ? null : _extFromType(h.value('content-type'));
        final hasExt = RegExp(r'\.[A-Za-z0-9]{2,5}$').hasMatch(item.title);
        final t = hasExt ? item.title : '${item.title}${typed ?? fallbackExt}';
        // User ne naam khud likha ho to wohi (ext na ho to asli wali laga do)
        var name = item.fileName.isNotEmpty ? item.fileName : ((h == null ? null : _nameFromHeaders(h)) ?? t);
        if (item.fileName.isNotEmpty && !RegExp(r'\.[A-Za-z0-9]{2,5}$').hasMatch(name)) {
          final real = (h == null ? null : _nameFromHeaders(h)) ?? t;
          final d0 = real.lastIndexOf('.');
          name = '$name${d0 > 0 ? real.substring(d0) : fallbackExt}';
        }
        final dot = name.lastIndexOf('.');
        final base = dot > 0 ? name.substring(0, dot) : name;
        final ext = dot > 0 ? name.substring(dot) : fallbackExt;
        name = '${_clean(base)}$ext';
        // Usi waqt chalti doosri file ka bhi yehi naam ho sakta hai (list mein "video.mp4" kai dafa)
        final p = _uniquePath(dir.path, name,
            taken: {for (final o in items) if (!identical(o, item) && o.running && o.url != item.url) _names[o.id] ?? o.path});
        return _names[item.id] = p;
      }

      var done = false;
      // Seedhi file: 60 sec (Tor 2 min) tak ek byte bhi na aaye to rabta toota maano aur wahin se dobara.
      // (Pehle 15 minute intezar hota tha - download atka hua dikhta tha.) Server wale link ko tayyari ka waqt chahiye.
      final idle = direct ? Duration(seconds: Tor.I.isOn ? 120 : 60) : null;
      // IDM jaisa: direct file ko kai hisson mein ek saath.
      if (direct && Settings.connections > 1) {
        done = await _segmented(item, dio, url, nameFor, hdr: hdr, idle: idle);
      }
      if (!done) {
        item.parts = 1;
        if (direct) {
          final first = _whole.remove(item.id);
          item.status = DlStatus.downloading;
          _changed();
          try {
            final (path, size) = await streamInto(dio, url, (h) => item.path = nameFor(h),
                headers: hdr, token: item.token, idle: idle!, first: first, gate: item._gate, onData: (got, total) {
              item.received = got;
              item.total = total;
              _changed(force: false);
            });
            await File('$path.nxpart').rename(path);
            item.received = item.total = size;
          } catch (e) {
            if (item.path.isNotEmpty) await _clearParts(item.path);
            if (e is FileSystemException) throw Exception('Storage: file likhi nahi ja saki (${e.message}, code ${e.osError?.errorCode ?? 0})');
            rethrow;
          }
        } else {
        await dio.download(
          url,
          (Headers h) {
            item.path = nameFor(h);
            return item.path;
          },
          cancelToken: item.token,
          deleteOnError: true,
          options: Options(headers: hdr, receiveTimeout: idle),
          onReceiveProgress: (rec, total) {
            item.status = DlStatus.downloading;
            item.received = rec;
            item.total = total > 0 ? total : 0;
            _changed(force: false);
          },
        );
        }
      }
      // "Film.mkv.zip" -> "Film.mkv"
      if (ArchiveFiles.videoZip(item.path)) {
        item.stage = 'zip';
        _changed();
        final dir = File(item.path).parent.path;
        final np = await ArchiveFiles.openVideoZip(item.path, (n) => _uniquePath(dir, safeName(n)), onProgress: (p) {
          item.pct = p;
          _changed(force: false);
        }, onJob: (j) => item.token?.whenCancel.then((_) => j.cancel()));
        item.pct = null;
        item.stage = '';
        if (np != item.path) {
          item.path = np;
          item.total = item.received = await File(np).length();
        }
      }
      // Codec: video H.264 MP4 na ho to phone par badal do
      if (Settings.h264 && YtDlp.supported && PageFind.videoFile.hasMatch(item.path)) {
        item.status = DlStatus.downloading;
        final np = await YtDlp.ensureH264(item.id, item.path, onProgress: (p, stage) {
          item.pct = p;
          item.stage = stage;
          _changed(force: false);
        });
        item.pct = null;
        item.stage = '';
        if (np != item.path) {
          item.path = np;
          try {
            item.total = item.received = await File(np).length();
          } catch (_) {}
        }
      }
      item.status = DlStatus.done;
      if (item.total == 0) item.total = item.received;
      await Bg.gallery(item.path);
      onDone?.call(item);
      if (item.thumbnail.isEmpty || item.thumbnail.startsWith('http')) await _localThumb(item);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        item.status = DlStatus.cancelled;
        if (item.paused) item.error = '';
      } else {
        item.status = DlStatus.failed;
        item.why = reason(e);
        item.error = await _readError(e);
        const netTypes = [
          DioExceptionType.connectionTimeout,
          DioExceptionType.receiveTimeout,
          DioExceptionType.sendTimeout,
          DioExceptionType.connectionError,
          DioExceptionType.unknown,
        ];
        if (netTypes.contains(e.type) && e.response == null) {
          item.error = 'File wale server ka rabta toot gaya (${item.why}). Dobara na chale to website se naya link lein.';
        }
        _fallback(item);
      }
    } catch (e) {
      if (item.status != DlStatus.cancelled) {
        item.status = DlStatus.failed;
        item.error = e.toString().replaceFirst('Exception: ', '');
        _fallback(item);
      }
    }
    item.token = null;
    _pump();
    await _save();
  }

  /// Error ki asal, chhoti wajah
  static String reason(Object e) {
    if (e is DioException) {
      final c = e.response?.statusCode;
      if (c != null) {
        final say = '${e.response?.extra['say'] ?? ''}';
        if (say == 'max_concurrent_downloads') return 'ye site ek waqt mein itne connections nahi deti';
        return 'server ka jawab $c${say.isEmpty ? '' : ' ($say)'}';
      }
      final h = e.requestOptions.uri.host;
      final x = switch (e.type) {
        DioExceptionType.connectionTimeout => 'connection nahi bana',
        DioExceptionType.receiveTimeout => 'server chup ho gaya',
        _ => reason(e.error ?? e.message ?? e.type.name),
      };
      return x.contains(h) ? x : '$h: $x';
    }
    if (e is TimeoutException) return 'server chup ho gaya';
    if (e is FileSystemException) return e.osError?.message ?? e.message;
    var t = (e is SocketException ? (e.osError?.message.isNotEmpty == true ? e.osError!.message : e.message) : '$e')
        .replaceFirst('Exception: ', '')
        .replaceAll('\n', ' ');
    if (t.length > 90) t = '${t.substring(0, 90)}…';
    return t;
  }

  /// "ZIP file", "Video"... asli naam se
  static String kind(DownloadItem i) {
    if (!const ['Video', 'File', 'Direct file', 'Web'].contains(i.platform)) return i.platform;
    final n = (i.path.isNotEmpty ? i.path : i.title).toLowerCase();
    final x = RegExp(r'\.([a-z0-9]{2,5})$').firstMatch(n)?.group(1) ?? '';
    if (const ['zip', 'rar', '7z', 'apk', 'pdf', 'exe', 'iso', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'csv'].contains(x)) {
      return '${x.toUpperCase()} file';
    }
    if (const ['mp3', 'm4a', 'wav', 'aac', 'flac', 'ogg'].contains(x)) return 'Audio';
    return i.platform == 'Direct file' ? 'File' : i.platform;
  }

  static bool _netError(String e) {
    if (e.startsWith('Storage:')) return false; // phone ki jagah ka masla: net wali koshish ka faida nahi
    final l = e.toLowerCase();
    return const ['rabta', 'timed out', 'timeout', 'connection', 'reset', 'network', 'socket', 'unable to download',
        'errno', 'host lookup', 'failed host', 'broken pipe', 'software caused']
        .any(l.contains);
  }

  void _fallback(DownloadItem item) {
    // X waghera ka seedha link purana / band ho gaya: ek dafa khud naya link lao
    if (own(item.url) && item.qid.startsWith(LocalExtract.directPrefix) && !item.linkRefreshed && item.status == DlStatus.failed &&
        RegExp(r'\b(401|403|404|410)\b').hasMatch('${item.why} ${item.error}')) {
      item.linkRefreshed = true;
      _fresh(item);
      return;
    }
    if (_torFallback(item)) return;
    _ytFallback(item).then((done) {
      if (!done) _autoRetry(item);
    });
  }

  /// YouTube ne phone ke yt-dlp se login / "bot nahi ho" maanga -> YouTube ki apni stream (login nahi chahiye)
  Future<bool> _ytFallback(DownloadItem item) async {
    if (item.platform == 'YouTube' && item.qid.startsWith(LocalExtract.directPrefix) && !item.ytAlt && YtDlp.supported) {
      // YouTube ki seedhi stream ne mana kiya (403) -> yt-dlp (doosre YouTube clients ke saath)
      item.ytAlt = true;
      final h = RegExp(r'(\d{3,4})p').firstMatch(item.quality)?.group(1);
      item.qid = item.quality.startsWith('Audio') ? 'ytdlp:audio' : 'ytdlp:${h ?? 'best'}';
      item.status = DlStatus.queued;
      item.error = '';
      item.received = item.total = 0;
      item.pct = null;
      Future.delayed(const Duration(milliseconds: 500), _pump);
      _changed();
      return true;
    }
    if (item.platform != 'YouTube' || !item.qid.startsWith('ytdlp') || item.ytAlt) return false;
    // yt-dlp (dono client sets) fail: koi bhi wajah ho, ek dafa YouTube ki seedhi stream try karo
    if (item.status == DlStatus.cancelled) return false;
    item.ytAlt = true;
    // Doosra raasta dhoondte waqt laal "Fail" na dikhe
    final err = item.error;
    item.status = DlStatus.preparing;
    item.error = '';
    _changed();
    bool giveUp() {
      if (item.status != DlStatus.cancelled) {
        item.status = DlStatus.failed;
        item.error = err;
        _changed();
      }
      return false;
    }
    try {
      final info = await LocalExtract.tryInfo(item.url);
      if (info == null) return giveUp();
      final direct = info.qualities.where((q) => q.id.startsWith(LocalExtract.directPrefix)).toList();
      Quality? pick;
      if (item.qid.endsWith(':audio')) {
        pick = direct.where((q) => q.label.startsWith('Audio')).firstOrNull;
      } else {
        final want = int.tryParse(item.qid.split(':').last) ?? 9999;
        final vids = direct.where((q) => !q.label.startsWith('Audio')).toList();
        int h(Quality q) => int.tryParse(q.label.split('p').first) ?? 0;
        vids.sort((a, b) => h(b).compareTo(h(a)));
        pick = vids.where((q) => h(q) <= want).firstOrNull ?? vids.lastOrNull;
      }
      if (pick == null) return giveUp();
      item.qid = pick.id;
      item.quality = '${pick.label.replaceAll(' (phone)', '')} (YouTube)';
      item.status = DlStatus.queued;
      item.error = '';
      item.received = item.total = 0;
      item.pct = null;
      Future.delayed(const Duration(milliseconds: 500), _pump);
      _changed();
      return true;
    } catch (_) {
      return giveUp();
    }
  }

  /// Tor par seedhi file link na chale to yt-dlp (Tor) se usi quality mein dobara
  bool _torFallback(DownloadItem item) {
    if (!Tor.I.isOn || !item.qid.startsWith(LocalExtract.directPrefix) || Api.isDirect(item.url)) return false;
    if (!YtDlp.supported || item.platform == 'Instagram' || item.platform.startsWith('X') || item.platform == 'YouTube') return false;
    // Pehle: page dobara parh kar NAYA link (purana link us waqt ke raaste se jura tha / expire ho gaya)
    if (!item.linkRefreshed) {
      item.linkRefreshed = true;
      item.status = DlStatus.preparing;
      item.error = '';
      _changed();
      () async {
        try {
          final pm = await LocalExtract.pageMedia(item.url, via: Tor.I.dio());
          final qs = pm?.qualities ?? const <Quality>[];
          Quality? q;
          for (final x in qs) {
            if (x.label == item.quality) q = x;
          }
          q ??= qs.where((x) => x.id.startsWith(LocalExtract.directPrefix)).firstOrNull;
          if (q != null && item.status != DlStatus.cancelled) {
            item.qid = q.id;
            item.status = DlStatus.queued;
            item.received = item.total = 0;
            item.pct = null;
            _pump();
            return;
          }
        } catch (_) {}
        if (item.status != DlStatus.cancelled) {
          item.status = DlStatus.failed;
          item.error = 'Site ne video ka link rok diya / purana ho gaya. Dobara Grab karein (naya link milega).';
          _changed();
          _save();
        }
      }();
      return true;
    }
    final q = RegExp(r'(\d{3,4})p').firstMatch(item.quality)?.group(1) ?? 'best';
    item.qid = 'ytdlp-tor:$q';
    item.status = DlStatus.queued;
    item.error = '';
    item.received = item.total = 0;
    item.pct = null;
    try {
      if (item.path.isNotEmpty && File(item.path).existsSync()) File(item.path).deleteSync();
    } catch (_) {}
    item.path = '';
    Future.delayed(const Duration(seconds: 1), _pump);
    return true;
  }

  /// Net toota ho to 5 second baad khud dobara (jahan ruka tha wahin se)
  bool _autoRetry(DownloadItem item) {
    final tor = item.qid.startsWith('ytdlp-tor:');
    // Bari file: net lamba bhi jaye (screen lock, WiFi so jaye) to haar mat maano - data mehfooz hai, aata rahe to ginti zero
    final keep = !item.isYtdlp && item.path.isNotEmpty && File('${item.path}.parts').existsSync();
    final max = tor ? 10 : keep ? 60 : 3;
    // Tor par 403 = us exit IP ko site ne roka; naye raaste se dobara
    final blocked = tor && RegExp(r'HTTP Error 4(03|04|10|29|51)|Forbidden|legal reasons|File nahi bani|fragment|timed out', caseSensitive: false).hasMatch(item.error);
    // Server ne sab connections roke (403 waghera): 1 minute ruk kar ek dafa khud dobara (aksar khul jata hai)
    final stopped = item.error.startsWith('Server ne download rok diya') && item.tries < (keep ? 5 : 1);
    if (item.status == DlStatus.cancelled || item.tries >= max || !(_netError(item.error) || blocked || stopped)) return false;
    item.tries++;
    item.status = DlStatus.queued;
    if (item.why.isEmpty) item.why = reason(item.error);
    item.error = '';
    final wait = stopped ? const [60, 120, 300, 600, 900][min(item.tries, 5) - 1] : min(60, 5 * item.tries);
    item.retryAt = DateTime.now().add(Duration(seconds: wait));
    Future.delayed(Duration(seconds: wait + 1), _pump);
    return true;
  }

  /// Phone ke andar yt-dlp se download, phir Downloads/NexGrab mein asli naam ke saath.
  /// Browser khole bina dobara (Resume / retry): app khud YouTube ka page kholti hai, extension us se data bhejti hai
  static Future<void> Function(String url) openUrl = (u) async => Process.start('rundll32.exe', ['url.dll,FileProtocolHandler', u]);
  static String capUrl(DownloadItem d) =>
      '${d.url}#nxcap=${d.id}.${d.qid.substring(4)}';

  Future<void> _runCapture(DownloadItem item) async {
    final mp3 = item.qid == 'cap:0';
    Capture? c;
    Timer? dog;
    try {
      var dir = await saveDir();
      if (item.dir.isNotEmpty) {
        try {
          dir = await Directory(item.dir).create(recursive: true);
        } catch (_) {}
      }
      var base = item.fileName.isNotEmpty ? item.fileName : item.title;
      final bd = base.lastIndexOf('.');
      if (item.fileName.isNotEmpty && bd > 0 && base.length - bd <= 5) base = base.substring(0, bd);
      final cap = c = Capture.open(item.id, fixPath('${dir.path}/nexgrab-${item.id}'));
      item.status = DlStatus.downloading;
      item.pct = 0;
      item.received = 0;
      item.why = 'Chrome se video aa rahi hai';
      cap.onMove = () {
        item.received = cap.got;
        item.pct = cap.p;
        _changed(force: false);
      };
      item.token?.whenCancel.then((_) => cap.fail(Exception('Ruka hua')));
      _changed();
      final t0 = DateTime.now();
      var opened = false;
      dog = Timer.periodic(const Duration(seconds: 1), (_) {
        final s = DateTime.now().difference(t0).inSeconds;
        if (!cap.hello && !opened && s >= 8) {
          opened = true;
          openUrl(capUrl(item)).ignore();
        }
        if (!cap.hello && s >= 60) {
          cap.fail(Exception('Chrome se jawab nahi aaya. YouTube ki video khol kar NexGrab ka Download button dobara dabayein.'));
        }
        if (cap.hello && DateTime.now().difference(cap.last).inSeconds > 100) {
          cap.fail(Exception('Chrome se video ka data aana band ho gaya. Dobara Download dabayein.'));
        }
        _changed(force: false);
      });
      await cap.done;
      await cap.close();
      item.stage = 'convert';
      _changed();
      final out = _uniquePath(dir.path, '${_clean(base)}${mp3 ? '.mp3' : '.mp4'}');
      final a = cap.file('a').path;
      final err = await DesktopYtDlp.ffmpeg(mp3
          ? ['-i', a, '-vn', '-c:a', 'libmp3lame', '-b:a', '192k', out]
          : [
              '-i', cap.file('v').path, '-i', a, '-map', '0:v:0', '-map', '1:a:0', '-c:v', 'copy', //
              ...(await cap.webm('a') ? ['-c:a', 'aac', '-b:a', '192k'] : ['-c:a', 'copy']), '-movflags', '+faststart', out,
            ]);
      final f = File(out);
      if (!await f.exists() || await f.length() < 1024) throw Exception('File nahi ban saki: ${err.split('\n').first}');
      item.stage = '';
      item.why = '';
      item.pct = null;
      item.path = out;
      item.total = item.received = await f.length();
      item.status = DlStatus.done;
      onDone?.call(item);
      if (item.thumbnail.isEmpty || item.thumbnail.startsWith('http')) await _localThumb(item);
    } catch (e) {
      item.pct = null;
      item.stage = '';
      item.why = '';
      if (item.token?.isCancelled ?? false) {
        item.status = DlStatus.cancelled;
      } else {
        item.status = DlStatus.failed;
        item.error = '$e'.replaceFirst('Exception: ', '');
      }
    } finally {
      dog?.cancel();
      await c?.clean();
      WinGhost.done(item.id);
    }
    _pump();
    await _save();
  }

  Future<void> _runYtdlp(DownloadItem item) async {
    // ytdlpurl:<m3u8> = page se mila video stream, yt-dlp seedha usi ko utaare
    final direct = item.qid.startsWith('ytdlpurl:');
    final target = direct ? item.qid.substring('ytdlpurl:'.length) : item.url;
    final viaTor = item.qid.startsWith('ytdlp-tor:') ||
        (direct && Tor.I.supported && (Tor.I.isOn || Api.isOnion(item.url)) && !Api.noTor(item.url));
    final q = direct ? 'best' : item.qid.substring(item.qid.indexOf(':') + 1);
    // Nigrani: 3 minute tak yt-dlp se kuch na aaye (net atak gaya) to rok kar wahin se dobara
    var last = DateTime.now();
    var stalled = false;
    final dog = Timer.periodic(const Duration(seconds: 15), (_) {
      // H.264 convert (100% ke baad) lamba chal sakta hai - us dauran net wali nigrani nahi
      if (item.status == DlStatus.downloading && item.stage != 'convert' && DateTime.now().difference(last) > const Duration(minutes: 3)) {
        stalled = true;
        YtDlp.cancel(item.id);
      }
    });
    try {
      if (viaTor && !await Tor.I.ensure()) {
        throw Exception('Tor start nahi ho saka. Settings mein Tor on kar ke dobara try karein.');
      }
      item.status = DlStatus.downloading;
      item.pct = 0;
      item.parts = viaTor ? 4 : 8; // yt-dlp --concurrent-fragments
      _changed();
      if (Platform.isWindows) DesktopYtDlp.limits[item.id] = item.limitOn ? item.limitKb : 0;
      final temp = await YtDlp.download(item.id, target, q, referer: YtDlp.referers[item.url] ?? (direct ? item.url : null),
          proxy: viaTor ? (item.tries == 0 ? Tor.I.proxyUrl : Tor.I.proxyFor('${item.id}-${item.tries}')) : null, h264: Settings.h264, conns: ytConns(Settings.connections * 2, many ? Settings.maxParallel : min(Settings.maxParallel, activeCount)), onProgress: (p, stage) {
        last = DateTime.now();
        item.pct = p;
        item.stage = stage;
        final sz = YtDlp.sizes[item.id] ?? 0;
        if (sz > 0 && stage != 'convert') {
          item.total = sz;
          item.received = (sz * p).round();
        }
        _changed(force: false);
      });
      item.stage = '';
      if (item.status == DlStatus.cancelled) return;
      var dir = await saveDir();
      if (item.dir.isNotEmpty) {
        try {
          final d = Directory(item.dir);
          if (!await d.exists()) await d.create(recursive: true);
          dir = d;
        } catch (_) {}
      }
      final src = File(temp);
      final dot = temp.lastIndexOf('.');
      final ext = dot > 0 ? temp.substring(dot) : (q == 'audio' ? '.mp3' : '.mp4');
      // User ka likha naam (ext yt-dlp wali hi rahe - mp3/mp4 jo bani)
      var base = item.fileName.isNotEmpty ? item.fileName : item.title;
      final bd = base.lastIndexOf('.');
      if (item.fileName.isNotEmpty && bd > 0 && base.length - bd <= 5) base = base.substring(0, bd);
      final dest = _uniquePath(dir.path, '${_clean(base)}$ext');
      try {
        await src.rename(dest);
      } catch (_) {
        await src.copy(dest);
        try {
          await src.delete();
        } catch (_) {}
      }
      item.path = dest;
      item.total = item.received = await File(dest).length();
      item.pct = null;
      item.status = DlStatus.done;
      await Bg.gallery(dest);
      onDone?.call(item);
      if (item.thumbnail.isEmpty || item.thumbnail.startsWith('http')) await _localThumb(item);
    } catch (e) {
      if (stalled && item.status != DlStatus.cancelled) {
        item.status = DlStatus.failed;
        item.error = 'Net ka rabta toot gaya (3 minute se koi data nahi aaya) - wahin se dobara';
      } else if (item.status != DlStatus.cancelled) {
        item.status = DlStatus.failed;
        item.error = e.toString().replaceFirst('Exception: ', '');
        // Band site ka yt-dlp hissa toota hua: asal baat batao (link ruk gaya), gumraah karne wala error nahi
        if (item.qid.startsWith('ytdlp-tor:') && YtDlp.maybeBlockedPage(item.error)) {
          item.error = 'Site ne video ka link rok diya. Dobara Grab karein (naya link milega).';
        }
      }
      item.pct = null;
      // YouTube login/bot -> YouTube ki apni stream; Tor block -> naya raasta
      if (item.status == DlStatus.failed) {
        _fallback(item);
      } else {
        _autoRetry(item);
      }
    } finally {
      dog.cancel();
    }
    _pump();
    await _save();
  }

  /// Range support ho to file ko N hisson mein parallel download karta hai.
  final _whole = <String, Response<ResponseBody>?>{};

  Future<bool> _segmented(DownloadItem item, Dio dio, String url, String Function(Headers?) nameFor,
      {Map<String, String> hdr = const {}, Duration? idle}) async {
    int total = 0;
    String path = '';
    Response<ResponseBody>? first; // pehla jawab: zaya mat karo, isi se data lo
    // Resume: pichli dafa ka size aur jagah (wahi file ho to hisse rakh lo)
    final prevTotal = item.total, prevPath = item.path;
    final has = prevPath.isNotEmpty && await File('$prevPath.parts').exists();
    final fresh = !has && !(Uri.tryParse(url)?.host.contains('googlevideo.com') ?? false);
    Exception stop(int code) {
      item.why = 'server ne roka${code > 0 ? ' ($code)' : ''}';
      return Exception('Server ne download rok diya${code > 0 ? ' ($code)' : ''} - jo aa chuka wo mehfooz hai. '
        'Aksar link ki muddat khatam ho jati hai: website par jaa kar dobara Download dabayein, wahin se chalegi. '
        'Ya thori der baad ↻ dabayein.');
    }

    // Website ka link aksar aage kisi asli file server par bhejta hai: har hisse ke liye dobara website se na poocho
    var real = url;
    var rh = hdr;
    try {
      final r = await dio.get<ResponseBody>(
        url,
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: idle,
          // Nayi file: poori maango aur isi jawab se shuru karo. Kai file servers ka link ek hi dafa chalta hai.
          headers: {...hdr, 'Range': fresh ? 'bytes=0-' : 'bytes=0-0', 'Accept-Encoding': 'identity'},
          validateStatus: (s) => s != null && s < 400,
        ),
        cancelToken: item.token,
      );
      final cr = r.headers.value('content-range') ?? '';
      try {
        // 200 = server poori file bhej raha hai: mat utaaro, bas band karo
        if (fresh) {
          first = r;
        } else if (r.statusCode == 206) {
          await r.data?.stream.drain<void>();
        } else {
          await r.data?.stream.listen(null, onError: (_) {}).cancel();
        }
      } catch (_) {}
      if (r.statusCode != 206) {
        if (has) throw stop(r.statusCode ?? 0); // aaya hua data chhor kar zero se shuru mat karo
        _whole[item.id] = first;
        return false;
      }
      item.resumable = true;
      if (r.realUri.hasScheme && r.realUri.toString() != url) {
        real = r.realUri.toString();
        // Doosre server ko pehli site ki cookies mat do
        if (r.realUri.host != Uri.parse(url).host) rh = {...hdr}..removeWhere((k, _) => k.toLowerCase() == 'cookie');
      }
      total = int.tryParse(cr.split('/').last.trim()) ?? 0;
      if (total >= 2 * 1024 * 1024) path = nameFor(r.headers);
    } catch (e) {
      if (e is! DioException || CancelToken.isCancel(e)) rethrow;
      final code = e.response?.statusCode ?? 0;
      // Net ka jhatka: thori der baad dobara (pehle yahan poori file ek connection se ZERO se shuru ho jati thi)
      if (code == 0) rethrow;
      final rs = e.response;
      if (rs is Response<ResponseBody>) {
        final no = finalRefusal(await refusalOf(rs));
        if (no != null) throw Exception('Site ne mana kiya: $no');
      }
      if (has) throw stop(code);
      return false;
    }
    if (total < 2 * 1024 * 1024) {
      if (has) throw stop(0);
      _whole[item.id] = first;
      return false; // chhoti file: seedha
    }
    if (has && prevTotal == total) path = _names[item.id] = prevPath;
    if (items.any((o) => !identical(o, item) && o.running && o.path == path)) {
      dropBody(first);
      throw Exception('Yehi file pehle se download ho rahi hai');
    }

    final n = item.single ? 1 : connectionsFor(real, Settings.connections,
        shared: items.any((o) => !identical(o, item) && o.running && Uri.tryParse(o.url)?.host == Uri.tryParse(url)?.host));
    item.parts = n;
    // YouTube (googlevideo) 10MB ke tukre maangta hai. Baqi sab: poora hissa ek hi request mein (IDM jaisa) - data
    // seedha file mein likha jata hai, is liye toote to kuch zaya nahi hota aur server par requests bahut kam.
    final yt = Uri.tryParse(url)?.host.contains('googlevideo.com') == true;
    final chunk = yt ? 10 * 1024 * 1024 : 8 * 1024 * 1024;
    final span = yt ? chunk : 0;
    // Resume: wohi file (naam + size) - chahe purani entry ho ya website se naya link (naqsha size check karta hai)
    final meta = File('$path.parts');
    final keep = await PlanSaver.readable(meta);
    // IDM jaisa: saare hisse seedha EK file mein apni apni jagah likhe jate hain - aakhir mein jorna nahi parta.
    // Download ke dauran naam ".nxpart", poori hote hi asli naam (foran).
    final data = File('$path.nxpart');
    String fileFor(int i) => '$path.part$i';
    SegPlan? plan;
    if (keep && await data.exists() && await data.length() == total) {
      plan = SegPlan.fromJson(await meta.readAsString(), total, chunk, fileFor, (f) => 0, span: span);
    } else if (keep) {
      // Purane version (alag part files) ka adhoora download: ek dafa hisse naye tareeqe ki file mein daal do
      final old = SegPlan.fromJson(await meta.readAsString(), total, chunk, fileFor, (f) {
        final x = File(f);
        return x.existsSync() ? x.lengthSync() : 0;
      }, span: span);
      if (old != null && old.received > 0) {
        try {
          item.stage = 'merge';
          _changed();
          final big = await BigFile.open(data.path);
          try {
            await big.truncate(total);
            for (final x in old.segs) {
              final pf = File(x.file);
              if (x.have <= 0 || !await pf.exists()) continue;
              final src = await pf.open();
              try {
                var left = x.have;
                while (left > 0) {
                  final b = await src.read(left < (1 << 20) ? left : (1 << 20));
                  if (b.isEmpty) break;
                  await big.write(b, x.start + x.have - left);
                  left -= b.length;
                }
              } finally {
                await src.close();
              }
            }
          } finally {
            await big.close();
          }
          for (final x in old.segs) {
            try {
              await File(x.file).delete();
            } catch (_) {}
          }
          plan = old;
          await meta.writeAsString(old.toJson());
        } catch (_) {
          plan = null;
        } finally {
          item.stage = '';
        }
      }
    }
    if (plan == null) {
      await _clearParts(path);
      plan = SegPlan.fresh(total, n, chunk, fileFor, span: span);
      // Poori jagah pehle se (file total size ki) - har hissa seedha apni jagah
      final big = await BigFile.open(data.path);
      try {
        await big.truncate(total);
      } finally {
        await big.close();
      }
    }
    final pl = plan;
    if (item.recheck) {
      item.recheck = false;
      await trimHoles(data, pl.segs);
    }
    if (!pl.segs.any((x) => x.next == 0)) {
      dropBody(first); // pehla tukra pehle se mojood
      first = null;
    }
    // Jagah pehle hi dekh lo: beech mein bhar jaye to data kharab ho sakta hai
    const spare = 150 * 1024 * 1024;
    var free = await Bg.free(data.parent.path);
    var freeAt = DateTime.now();
    String full() => 'Storage: phone mein jagah kam hai. Khaali: ${fmtBytes(max(0, free))}, is file ko abhi '
        '${fmtBytes(total - pl.received + spare)} chahiye. Jagah khaali karein phir ↻ dabayein (aaya hua data mehfooz hai).';
    if (free >= 0 && free < total - pl.received + spare) {
      dropBody(first);
      item.path = path;
      item.total = total;
      await PlanSaver(meta, pl.toJson).save();
      throw Exception(full());
    }
    void show() {
      final o = pl.ordered;
      item.segGot = [for (final x in o) min(x.size, x.have)];
      item.segNeed = [for (final x in o) x.size];
      item.received = item.segGot.fold(0, (a, b) => a + b);
    }

    final saver = PlanSaver(meta, pl.toJson);
    item.path = path;
    item.total = total;
    item.status = DlStatus.downloading;
    item.stage = '';
    show();
    _changed();
    await saver.save();
    _save(); // jagah aur size bhi yaad: app maari jaye to resume ko pata ho
    final began = item.received;
    final tries = Tor.I.isOn ? 10 : 6;
    final fails = <Seg, int>{};
    var shown = DateTime.now();
    var fed = DateTime.fromMillisecondsSinceEpoch(0); // aakhri dafa kisi bhi connection par data kab aaya
    // Is dafa ke saare connections ka token: user roke ya bara masla ho to sab ek saath band
    final all = CancelToken();
    item.token?.whenCancel.then((_) => all.isCancelled ? null : all.cancel('user'));
    try {
      await pl.run(n, (sg, from, to) async {
        final had = sg.have;
        final use = from == 0 ? first : null;
        first = null; // sirf pehli request par
        try {
          await fetchInto(dio, real, data.path, sg, from, to,
              first: use, gate: item._gate, headers: rh, token: all, idle: idle ?? const Duration(seconds: 60), onData: () {
            saver.tick();
            final now = fed = DateTime.now();
            item.why = '';
            if (now.difference(freeAt).inSeconds >= 5) {
              freeAt = now;
              Bg.free(data.parent.path).then((v) => free = v);
            }
            if (free >= 0 && free < spare ~/ 3) throw const _NoSpace();
            if (now.difference(shown).inMilliseconds < 250) return;
            shown = now;
            show();
            if (item.received - began > 4 * 1024 * 1024) item.tries = item.revived = 0; // chal raha hai
            _changed(force: false);
          });
          fails[sg] = 0;
        } catch (e) {
          if (all.isCancelled) rethrow;
          item.why = reason(e);
          if (sg.have > had) fails[sg] = 0;
          final f = (fails[sg] ?? 0) + 1;
          fails[sg] = f;
          // Server ne ye connection roka (aksar bahut connections par): baqi hissa utha lenge, ye thori der baad wapas
          final code = e is DioException ? (e.response?.statusCode ?? 0) : e is NoRange ? 403 : 0;
          final last = e is DioException ? finalRefusal('${e.response?.extra['say'] ?? ''}') : null;
          if (last != null) throw Exception('Site ne mana kiya: $last');
          final no = code == 403 || code == 429 || code == 503; // foran maan lo, dobara mat khatkhatao
          // Baqi connections par data aa raha hai aur yahan bilkul nahi: ye bhi server ki rukawat hai (bas chup chaap)
          final shut = code == 0 && sg.have <= had && pl.segs.where((x) => x.busy).length > 1 && DateTime.now().difference(fed).inSeconds < 20;
          if (no || shut) {
            fails[sg] = 0;
            item.capWhy = item.why;
            // Asli link badal gaya / khatam ho gaya ho to agli dafa website wale link se naya milega
            real = url;
            rh = hdr;
            throw SegDrop(e);
          }
          if (e is _NoSpace) throw Exception(full());
          if (e is FileSystemException) {
            free = await Bg.free(data.parent.path);
            if (free >= 0 && free < spare) throw Exception(full());
            final os = e.osError?.errorCode ?? 0;
            // Waqti masla (jagah mojood hai): file dobara khol kar koshish
            if (os != 28 && os != 112 && f < tries) {
              await Future.delayed(Duration(seconds: f * 2));
              return;
            }
            item.recheck = true;
            throw Exception(os == 28 || os == 112
                ? 'Storage: phone / disk mein jagah khatam. ${fmtBytes(total)} ki file ke liye jagah khaali karein, phir ↻ dabayein (aaya hua data mehfooz hai).'
                : 'Storage: file likhi nahi ja saki (${e.message}, code $os, khaali ${free < 0 ? '?' : fmtBytes(free)})');
          }
          if (f >= tries) {
            if (e is DioException && code > 0) rethrow;
            item.single = true; // agli koshish browser ki tarah ek hi connection se
            throw Exception('Net ka rabta toot gaya: ${item.why}');
          }
          await Future.delayed(Duration(seconds: 1 + f * 2));
        } finally {
          show();
          _changed(force: false);
        }
      }, onChange: () {
        item.parts = max(1, pl.segs.where((x) => x.busy).length);
        show();
        saver.tick(Duration.zero);
        _changed(force: false);
      }, quiet: yt ? 1 : 4, ramp: const Duration(milliseconds: 700), abort: () {
        if (!all.isCancelled) all.cancel('stop');
      }, stop: item.token?.whenCancel);
      await saver.save();
      item.parts = 0;
      if (!pl.complete || await data.length() != total) {
        throw Exception('File poori nahi aayi, dobara try karein');
      }
      await data.rename(path); // jorna nahi - sirf naam badla
      await _clearParts(path);
      return true;
    } on SegStalled catch (e) {
      final c = e.cause;
      final code = c is DioException ? (c.response?.statusCode ?? 0) : 0;
      await saver.save();
      throw stop(code);
    } catch (e) {
      // Pause ya net ki kharabi: hisse mehfooz (dobara koshish / Resume wahin se). Sirf user ke Cancel par saaf.
      await saver.save();
      if ((item.token?.isCancelled ?? false) && !item.paused) await _clearParts(path);
      rethrow;
    }
  }

  /// Is file ke saare adhoore hisse (part files + naqsha) saaf
  Future<void> _clearParts(String path) => clearParts(path);

  /// Is file ke adhoore tukre (.part0, .part0.t, .parts, .nxpart) hatao. Folder ek hi dafa dekho: pehle 256 naam ek ek kar ke
  /// poochte thay aur phone ki storage par har nayi download isi mein kai second ruki rehti thi.
  static Future<void> clearParts(String path) async {
    final name = path.split(RegExp(r'[\\/]')).last;
    final re = RegExp('^${RegExp.escape(name)}\\.(part\\d+(\\.t)?|parts|parts\\.tmp|nxpart)\$');
    try {
      final old = await File(path).parent.list(followLinks: false).where((e) => re.hasMatch(e.path.split(RegExp(r'[\\/]')).last)).toList();
      for (final f in old) {
        try {
          await File(f.path).delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<String> _readError(DioException e) async {
    final data = e.response?.data;
    try {
      if (data is ResponseBody) {
        final bytes = <int>[];
        await for (final c in data.stream) {
          bytes.addAll(c);
          if (bytes.length > 4000) break;
        }
        final txt = utf8.decode(bytes, allowMalformed: true);
        final j = jsonDecode(txt);
        if (j is Map && j['detail'] != null) return j['detail'].toString();
        return txt;
      }
    } catch (_) {}
    return Api.errorText(e);
  }

  void cancel(DownloadItem item) {
    if (item.isYtdlp && item.running) {
      item.status = DlStatus.cancelled;
      YtDlp.cancel(item.id);
      _changed();
      return;
    }
    if (item.status == DlStatus.queued) {
      item.status = DlStatus.cancelled;
      _pump();
      _save();
      return;
    }
    item.token?.cancel('user');
  }

  Future<void> remove(DownloadItem item, {bool deleteFile = false}) async {
    cancel(item);
    // Adhoore hisse (part files) bhi saaf
    // Adhoore hisse saaf - magar agar koi doosri entry (naye link wali) wohi file utaar rahi ho to nahi
    final shared = items.any((o) => !identical(o, item) && o.path == item.path && o.status != DlStatus.done);
    if (item.status != DlStatus.done && item.path.isNotEmpty && !shared) await _clearParts(item.path);
    // yt-dlp (YouTube waghera) ke adhoore tukre: pehle wo ruk jaye, phir saaf
    if (Platform.isAndroid && item.isYtdlp && item.status != DlStatus.done) {
      final d = await Leftovers.ytTemp(item.id);
      Future.delayed(const Duration(seconds: 2), () async {
        try {
          if (await d.exists()) await d.delete(recursive: true);
        } catch (_) {}
      });
    }
    if (deleteFile && item.path.isNotEmpty) {
      try {
        final f = File(item.path);
        if (await f.exists()) await f.delete();
        Bg.scan(item.path);
      } catch (_) {}
    }
    items.remove(item);
    _changed();
    await _save();
  }

  Future<void> clearFinished() async {
    items.removeWhere((e) => !e.active);
    _changed();
    await _save();
  }
}

String fmtBytes(int b) {
  if (b <= 0) return '0 B';
  const u = ['B', 'KB', 'MB', 'GB'];
  double v = b.toDouble();
  var i = 0;
  while (v >= 1024 && i < u.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(i == 0 ? 0 : 1)} ${u[i]}';
}

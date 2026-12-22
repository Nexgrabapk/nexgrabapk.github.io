import 'dart:async';
import 'dart:math';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import 'api.dart';
import 'bg.dart';
import 'local_extract.dart';
import 'seg_plan.dart';
import 'settings.dart';
import 'tor.dart';
import 'ytdlp.dart';

enum DlStatus { queued, preparing, downloading, done, failed, cancelled }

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
  /// Net tootne par khud dobara koshish (max 3, Tor par 6)
  int tries = 0;
  DateTime? retryAt;
  bool get isYtdlp => qid.startsWith('ytdlp');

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
      };

  static DownloadItem fromJson(Map<String, dynamic> j) {
    var st = DlStatus.values.firstWhere(
      (s) => s.name == j['status'],
      orElse: () => DlStatus.failed,
    );
    // App band hone par jo download beech mein tha, woh ab ruk chuka hai.
    if (st == DlStatus.queued || st == DlStatus.preparing || st == DlStatus.downloading) {
      st = DlStatus.cancelled;
    }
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
      path: j['path'] ?? '',
      error: j['error'] ?? '',
      createdAt: j['createdAt'] ?? 0,
    )
      ..qid = (j['qid'] ?? 'best').toString()
      ..dir = (j['dir'] ?? '').toString()
      ..fileName = (j['fileName'] ?? '').toString()
      ..held = j['held'] == true
      ..paused = j['paused'] == true;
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
      if (!RegExp(r'\.(mp4|m4v|mkv|webm|mov|3gp|avi)$').hasMatch(p)) return;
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

  static Future<Directory> saveDir() async {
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
        await probe.delete();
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
    var t = s.replaceAll(RegExp(r'[\\/:*?"<>|\n\r\t]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length > 90) t = t.substring(0, 90).trim();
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
      'video/x-matroska': '.mkv', 'video/3gpp': '.3gp', 'video/x-msvideo': '.avi', 'audio/ogg': '.ogg',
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

  static String _uniquePath(String dir, String name) {
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    var p = '$dir/$base$ext';
    var i = 1;
    while (File(p).existsSync()) {
      p = '$dir/$base ($i)$ext';
      i++;
    }
    return p;
  }

  /// Download khatam (PC: "Download complete" window)
  static void Function(DownloadItem item)? onDone;

  DownloadItem start(VideoInfo info, Quality q, {String dir = '', String name = '', bool later = false}) {
    final item = DownloadItem(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      url: info.url,
      title: info.title,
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
    item.error = '';
    item.tries = 0;
    item.retryAt = null;
    item.status = DlStatus.queued;
    _pump();
    _save();
  }

  void retry(DownloadItem old) {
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
    start(info, Quality(qid, old.quality));
  }

  String _qualityIdFromLabel(String label) {
    final l = label.toLowerCase();
    if (l.contains('original')) return 'original';
    if (l.contains('mp3') || l.contains('audio')) return 'audio';
    final m = RegExp(r'(\d{3,4})p').firstMatch(l);
    return m?.group(1) ?? 'best';
  }

  /// Queue: ek waqt mein [Settings.maxParallel] downloads.
  /// Tor se jane wala download (band sites / .onion). Social sites kabhi Tor par nahi.
  bool _torItem(DownloadItem e) =>
      !Api.noTor(e.url) && (Tor.I.isOn || e.qid.startsWith('ytdlp-tor:') || Api.isOnion(e.url));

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
      final pg = Uri.tryParse(item.url);
      final hdr = <String, String>{
        if (local) 'User-Agent': 'Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
        if (local && pg != null && pg.hasScheme) 'Referer': '${pg.scheme}://${pg.host}/',
        ...?extraHeaders[url], // site ki apni zaroorat (jaise TikTok) sab se upar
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
        return _uniquePath(dir.path, name);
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
      // Codec: video H.264 MP4 na ho to phone par badal do
      if (Settings.h264 && YtDlp.supported && RegExp(r'\.(webm|mkv|mov|avi|flv|3gp|ts|mp4|m4v)$', caseSensitive: false).hasMatch(item.path)) {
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
      Bg.scan(item.path);
      onDone?.call(item);
      if (item.thumbnail.isEmpty || item.thumbnail.startsWith('http')) await _localThumb(item);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        item.status = DlStatus.cancelled;
        if (item.paused) item.error = '';
      } else {
        item.status = DlStatus.failed;
        item.error = await _readError(e);
        const netTypes = [
          DioExceptionType.connectionTimeout,
          DioExceptionType.receiveTimeout,
          DioExceptionType.sendTimeout,
          DioExceptionType.connectionError,
          DioExceptionType.unknown,
        ];
        if (netTypes.contains(e.type) && !_netError(item.error)) item.error = 'Net ka rabta toot gaya: ${item.error}';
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

  static bool _netError(String e) {
    final l = e.toLowerCase();
    return const ['rabta', 'timed out', 'timeout', 'connection', 'reset', 'network', 'socket', 'unable to download',
        'errno', 'host lookup', 'failed host', 'broken pipe', 'software caused']
        .any(l.contains);
  }

  void _fallback(DownloadItem item) {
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
    if (!YtDlp.supported || item.platform == 'Instagram' || item.platform == 'X' || item.platform == 'YouTube') return false;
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
    final max = tor ? 10 : 3;
    // Tor par 403 = us exit IP ko site ne roka; naye raaste se dobara
    final blocked = tor && RegExp(r'HTTP Error 4(03|04|10|29|51)|Forbidden|legal reasons|File nahi bani|fragment|timed out', caseSensitive: false).hasMatch(item.error);
    // Server ne sab connections roke (403 waghera): 1 minute ruk kar ek dafa khud dobara (aksar khul jata hai)
    final stopped = item.error.startsWith('Server ne download rok diya') && item.tries < 1;
    if (item.status == DlStatus.cancelled || item.tries >= max || !(_netError(item.error) || blocked || stopped)) return false;
    item.tries++;
    item.status = DlStatus.queued;
    item.error = '';
    final wait = stopped ? 60 : 5 * item.tries;
    item.retryAt = DateTime.now().add(Duration(seconds: wait));
    Future.delayed(Duration(seconds: wait + 1), _pump);
    return true;
  }

  /// Phone ke andar yt-dlp se download, phir Downloads/NexGrab mein asli naam ke saath.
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
      final temp = await YtDlp.download(item.id, target, q, referer: YtDlp.referers[item.url] ?? (direct ? item.url : null),
          proxy: viaTor ? (item.tries == 0 ? Tor.I.proxyUrl : Tor.I.proxyFor('${item.id}-${item.tries}')) : null, h264: Settings.h264, conns: Settings.connections * 2, onProgress: (p, stage) {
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
      Bg.scan(dest);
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
  Future<bool> _segmented(DownloadItem item, Dio dio, String url, String Function(Headers?) nameFor,
      {Map<String, String> hdr = const {}, Duration? idle}) async {
    int total = 0;
    String path = '';
    // Resume: pichli dafa ka size aur jagah (wahi file ho to hisse rakh lo)
    final prevTotal = item.total, prevPath = item.path;
    try {
      final r = await dio.get<ResponseBody>(
        url,
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: idle,
          headers: {...hdr, 'Range': 'bytes=0-0'},
          validateStatus: (s) => s != null && s < 400,
        ),
        cancelToken: item.token,
      );
      final cr = r.headers.value('content-range') ?? '';
      try {
        await r.data?.stream.drain<void>();
      } catch (_) {}
      if (r.statusCode != 206) return false;
      item.resumable = true;
      total = int.tryParse(cr.split('/').last.trim()) ?? 0;
      if (total >= 2 * 1024 * 1024) path = nameFor(r.headers);
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) rethrow;
      return false;
    }
    if (total < 2 * 1024 * 1024) return false; // chhoti file: seedha

    final n = Tor.I.isOn ? min(4, Settings.connections) : Settings.connections;
    item.parts = n;
    // Tukron mein mango: YouTube (googlevideo) 10MB, baqi 32MB. Bari file (GBs) mein net toote to sirf
    // aakhri tukra dobara aata hai.
    final chunk = Uri.tryParse(url)?.host.contains('googlevideo.com') == true ? 10 * 1024 * 1024 : 32 * 1024 * 1024;
    // Resume: wohi file (naam + size) - chahe purani entry ho ya website se naya link (naqsha size check karta hai)
    final keep = (prevTotal == total && prevPath == path && prevPath.isNotEmpty) || path.isNotEmpty;
    final meta = File('$path.parts');
    // IDM jaisa: saare hisse seedha EK file mein apni apni jagah likhe jate hain - aakhir mein jorna nahi parta.
    // Download ke dauran naam ".nxpart", poori hote hi asli naam (foran).
    final data = File('$path.nxpart');
    String fileFor(int i) => '$path.part$i';
    SegPlan? plan;
    if (keep && await meta.exists() && await data.exists() && await data.length() == total) {
      plan = SegPlan.fromJson(await meta.readAsString(), total, chunk, fileFor, (f) => 0);
    } else if (keep && await meta.exists()) {
      // Purane version (alag part files) ka adhoora download: ek dafa hisse naye tareeqe ki file mein daal do
      final old = SegPlan.fromJson(await meta.readAsString(), total, chunk, fileFor, (f) {
        final x = File(f);
        return x.existsSync() ? x.lengthSync() : 0;
      });
      if (old != null && old.received > 0) {
        try {
          item.stage = 'merge';
          _changed();
          final raf = await data.open(mode: FileMode.write);
          try {
            await raf.truncate(total);
            for (final x in old.segs) {
              final pf = File(x.file);
              if (x.have <= 0 || !await pf.exists()) continue;
              await raf.setPosition(x.start);
              final src = await pf.open();
              try {
                var left = x.have;
                while (left > 0) {
                  final b = await src.read(left < (1 << 20) ? left : (1 << 20));
                  if (b.isEmpty) break;
                  await raf.writeFrom(b);
                  left -= b.length;
                }
              } finally {
                await src.close();
              }
            }
          } finally {
            await raf.close();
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
      plan = SegPlan.fresh(total, n, chunk, fileFor);
      // Poori jagah pehle se (file total size ki) - har hissa seedha apni jagah
      final raf = await data.open(mode: FileMode.write);
      try {
        await raf.truncate(total);
      } finally {
        await raf.close();
      }
    }
    final pl = plan;
    final live = <Seg, int>{}; // chalti request mein ab tak kitna aaya
    void show() {
      final o = pl.ordered;
      item.segGot = [for (final x in o) min(x.size, x.have + (live[x] ?? 0))];
      item.segNeed = [for (final x in o) x.size];
      item.received = item.segGot.fold(0, (a, b) => a + b);
    }

    Future<void> save() async {
      try {
        await meta.writeAsString(pl.toJson());
      } catch (_) {}
    }

    item.path = path;
    item.total = total;
    item.status = DlStatus.downloading;
    item.stage = '';
    show();
    _changed();
    await save();
    final tries = Tor.I.isOn ? 10 : 6;
    final fails = <Seg, int>{};
    try {
      await pl.run(n, (sg, from, to) async {
        final tmp = '${sg.file}.t';
        final need = to - from + 1;
        // Har tukre ka apna token: kuch server "bytes=X-Y" ka aakhir nazarandaz kar ke file ke aakhir tak bhejte
        // rehte hain - zaroorat poori hote hi ye request band (warna 100% par atka dikhta aur faltu data aata)
        final ct = CancelToken();
        var enough = false;
        var noRange = false;
        item.token?.whenCancel.then((_) {
          if (!ct.isCancelled) ct.cancel('user');
        });
        try {
          await dio.download(
            url,
            (Headers h) {
              // Server ne hissa (206 / Content-Range) nahi bheja balki poori file shuru se - ye data is jagah ka nahi
              if (h.value('content-range') == null) {
                noRange = true;
                ct.cancel('norange');
              }
              return tmp;
            },
            cancelToken: ct,
            deleteOnError: false, // toote to jitna aaya wo bacha kar jor dete hain (neeche)
            options: Options(headers: {...hdr, 'Range': 'bytes=$from-$to'}, receiveTimeout: idle),
            onReceiveProgress: (rec, _) {
              if (noRange) return;
              live[sg] = rec;
              if (rec >= need && !enough) {
                enough = true;
                ct.cancel('enough');
              }
              show();
              _changed(force: false);
            },
          );
          await _writePart(data.path, tmp, sg, need);
          fails[sg] = 0;
        } catch (e) {
          live.remove(sg);
          if (noRange) {
            try {
              if (await File(tmp).exists()) await File(tmp).delete();
            } catch (_) {}
            final f = (fails[sg] ?? 0) + 1;
            fails[sg] = f;
            if (f >= 2) throw SegDrop(Exception('Server ne hissa nahi diya'));
            await Future.delayed(const Duration(seconds: 3));
            return;
          }
          if (enough && !(item.token?.isCancelled ?? false)) {
            // Jitna chahiye tha aa gaya - baqi faltu tha
            await _writePart(data.path, tmp, sg, need);
            fails[sg] = 0;
            show();
            await save();
            return;
          }
          if (e is DioException && CancelToken.isCancel(e)) rethrow;
          // jitna aaya wo bhi bacha lo (sirf tab jab server ne sahi hissa bheja ho - 206)
          final ok = e is DioException && e.response?.statusCode == 206;
          try {
            if (ok) {
              await _writePart(data.path, tmp, sg, to - from + 1);
            } else if (await File(tmp).exists()) {
              await File(tmp).delete();
            }
          } catch (_) {}
          final f = (fails[sg] ?? 0) + 1;
          fails[sg] = f;
          // Server ne ye connection roka (403/429/503 - aksar bahut connections par): ye connection chhor do,
          // baqi connections hissa utha lenge. Sab ruk jayein tab hi download rukega (data mehfooz).
          final code = e is DioException ? (e.response?.statusCode ?? 0) : 0;
          if ((code == 403 || code == 429 || code == 503) && f >= 2) throw SegDrop(e);
          if (f >= tries) rethrow;
          await Future.delayed(Duration(seconds: 2 + f * 2));
        } finally {
          live.remove(sg);
          show();
          _changed(force: false);
        }
        await save();
      }, onChange: () {
        item.parts = pl.segs.where((x) => x.busy).length;
        show();
        save();
        _changed(force: false);
      });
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
      throw Exception('Server ne download rok diya${code > 0 ? ' ($code)' : ''} - ${fmtBytes(pl.received)} mehfooz hai. '
          'Aksar link ki muddat khatam ho jati hai: website par jaa kar dobara Download dabayein, jahan ruki thi wahin se chalegi. '
          'Ya thori der baad ↻ dabayein.');
    } catch (e) {
      // Pause ya net ki kharabi: hisse mehfooz (dobara koshish / Resume wahin se). Sirf user ke Cancel par saaf.
      if (item.status == DlStatus.cancelled || (e is DioException && CancelToken.isCancel(e) && !item.paused)) {
        await _clearParts(path);
      }
      rethrow;
    }
  }

  /// Tukra (tmp) asli file mein us ki jagah (sg.next) par likho - sirf utna jitna is tukre ka hissa tha
  Future<void> _writePart(String data, String tmp, Seg sg, int limit) async {
    final tf = File(tmp);
    if (!await tf.exists()) return;
    final len = await tf.length();
    var left = len < limit ? len : limit;
    if (left > 0) {
      final dst = await File(data).open(mode: FileMode.append); // append mode: setPosition se kahin bhi likh sakte hain
      final src = await tf.open();
      var wrote = 0;
      try {
        await dst.setPosition(sg.next);
        while (left > 0) {
          final b = await src.read(left < (1 << 20) ? left : (1 << 20));
          if (b.isEmpty) break;
          await dst.writeFrom(b);
          left -= b.length;
          wrote += b.length;
        }
      } finally {
        await src.close();
        await dst.close();
      }
      sg.have += wrote; // naqsha likhne ke BAAD barhao (save baad mein) - kabhi zyada nahi likha jata
    }
    await tf.delete();
  }

  /// Is file ke saare adhoore hisse (part files + naqsha) saaf
  Future<void> _clearParts(String path) async {
    for (var i = 0; i < 128; i++) {
      for (final x in ['.part$i', '.part$i.t']) {
        try {
          final f = File('$path$x');
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
    }
    for (final x in ['.parts', '.nxpart']) {
      try {
        final m = File('$path$x');
        if (await m.exists()) await m.delete();
      } catch (_) {}
    }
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

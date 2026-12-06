import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import 'api.dart';
import 'settings.dart';

enum DlStatus { preparing, downloading, done, failed, cancelled }

class DownloadItem {
  final String id;
  final String url;
  String title;
  final String thumbnail;
  final String platform;
  final String quality;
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

  double? get progress => total > 0 ? (received / total).clamp(0.0, 1.0) : null;
  bool get active => status == DlStatus.preparing || status == DlStatus.downloading;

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
      };

  static DownloadItem fromJson(Map<String, dynamic> j) {
    var st = DlStatus.values.firstWhere(
      (s) => s.name == j['status'],
      orElse: () => DlStatus.failed,
    );
    // App band hone par jo download beech mein tha, woh ab ruk chuka hai.
    if (st == DlStatus.preparing || st == DlStatus.downloading) st = DlStatus.cancelled;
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
    );
  }
}

class Downloads extends ChangeNotifier {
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

  int get activeCount => items.where((e) => e.active).length;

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

  DownloadItem start(VideoInfo info, Quality q) {
    final item = DownloadItem(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      url: info.url,
      title: info.title,
      thumbnail: info.thumbnail,
      platform: info.platform,
      quality: q.label,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    items.insert(0, item);
    notifyListeners();
    _run(item, q.id);
    return item;
  }

  void retry(DownloadItem old) {
    final qid = _qualityIdFromLabel(old.quality);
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

  Future<void> _run(DownloadItem item, String qid) async {
    item.token = CancelToken();
    String? finalPath;
    try {
      final dir = await saveDir();
      final url = Api.downloadUrl(item.url, qid);
      String fallbackExt = qid == 'audio' ? '.mp3' : '.mp4';
      if (qid == 'original') {
        final p = Uri.parse(item.url).path;
        final dot = p.lastIndexOf('.');
        if (dot > 0) fallbackExt = p.substring(dot);
      }
      await _dio.download(
        url,
        (Headers h) {
          final t = item.title.toLowerCase().endsWith(fallbackExt.toLowerCase())
              ? item.title
              : '${item.title}$fallbackExt';
          var name = _nameFromHeaders(h) ?? t;
          final dot = name.lastIndexOf('.');
          final base = dot > 0 ? name.substring(0, dot) : name;
          final ext = dot > 0 ? name.substring(dot) : fallbackExt;
          name = '${_clean(base)}$ext';
          finalPath = _uniquePath(dir.path, name);
          item.path = finalPath!;
          return finalPath!;
        },
        cancelToken: item.token,
        deleteOnError: true,
        onReceiveProgress: (rec, total) {
          item.status = DlStatus.downloading;
          item.received = rec;
          item.total = total > 0 ? total : 0;
          final now = DateTime.now();
          if (now.difference(_lastNotify).inMilliseconds > 250) {
            _lastNotify = now;
            notifyListeners();
          }
        },
      );
      item.status = DlStatus.done;
      if (item.total == 0) item.total = item.received;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        item.status = DlStatus.cancelled;
      } else {
        item.status = DlStatus.failed;
        item.error = await _readError(e);
      }
    } catch (e) {
      item.status = DlStatus.failed;
      item.error = e.toString();
    }
    item.token = null;
    notifyListeners();
    await _save();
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
    item.token?.cancel('user');
  }

  Future<void> remove(DownloadItem item, {bool deleteFile = false}) async {
    cancel(item);
    if (deleteFile && item.path.isNotEmpty) {
      try {
        final f = File(item.path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    items.remove(item);
    notifyListeners();
    await _save();
  }

  Future<void> clearFinished() async {
    items.removeWhere((e) => !e.active);
    notifyListeners();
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

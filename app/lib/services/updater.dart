import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../config.dart';
import '../theme.dart';
import 'api.dart';
import 'bg.dart';

/// In-app update: server ki /api/app/version check karta hai,
/// naya version ho to "Update" button dikhata hai aur APK install karwata hai.
class Updater {
  Updater._();

  static Future<void> check(BuildContext context, {bool silent = false}) async {
    final info = await Api.latestVersion();
    if (!context.mounted) return;
    if (info == null) {
      if (!silent) _snack(context, 'Update check nahi ho saka (server se jawab nahi mila).');
      return;
    }
    final remote = (info['version'] ?? '').toString();
    final apk = Platform.isAndroid
        ? (info['apk_url'] ?? '').toString()
        : (info['exe_url'] ?? '').toString();
    if (remote.isEmpty || !isNewer(remote, AppConfig.appVersion) || apk.isEmpty) {
      if (!silent) _snack(context, 'Aap latest version (${AppConfig.appVersion}) use kar rahe hain.');
      return;
    }
    final notes = (info['notes'] ?? '').toString();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: NX.card,
        title: Text('Naya version $remote'),
        content: Text(notes.isEmpty ? 'NexGrab ka naya version aa gaya hai.' : notes),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Baad mein')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Update')),
        ],
      ),
    );
    if (ok == true && context.mounted) await _download(context, apk, remote);
  }

  static Future<void> _download(BuildContext context, String url, String ver) async {
    final progress = ValueNotifier<double?>(null);
    final token = CancelToken();
    var sysId = 0;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        backgroundColor: NX.card,
        title: const Text('Update download ho raha hai'),
        content: ValueListenableBuilder<double?>(
          valueListenable: progress,
          builder: (ctx, v, child) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LinearProgressIndicator(value: v),
              const SizedBox(height: 8),
              Text(v == null ? '...' : '${(v * 100).toStringAsFixed(0)}%'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              token.cancel();
              if (sysId > 0) Bg.sysCancel(sysId);
              sysId = -1;
              Navigator.pop(c);
            },
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (Platform.isAndroid) {
      // Android ka Download Manager: doosri app kholo, screen lock karo, phir bhi chalta rehta hai
      try {
        sysId = await Bg.sysDownload(url, 'NexGrab-$ver.apk', 'NexGrab $ver update');
        var path = '';
        while (sysId > 0) {
          await Future.delayed(const Duration(milliseconds: 700));
          if (sysId <= 0) return;
          final st = await Bg.sysStatus(sysId);
          final s = (st['status'] ?? 0) as int;
          final done = (st['done'] ?? 0) as num, total = (st['total'] ?? 0) as num;
          progress.value = total > 0 ? done / total : null;
          if (s == 8) {
            path = (st['path'] ?? '').toString();
            break;
          }
          if (s == 16 || st.isEmpty) throw Exception('Download ruk gaya (code ${st['reason'] ?? '-'}). Net check kar ke dobara Update dabayein.');
        }
        if (sysId <= 0) return;
        if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
        if (path.isEmpty) {
          final d = await getExternalStorageDirectory();
          path = '${d?.path ?? ''}/../files/Download/NexGrab-$ver.apk';
        }
        final res = await OpenFilex.open(path, type: 'application/vnd.android.package-archive');
        if (res.type != ResultType.done && context.mounted) _snack(context, 'Install nahi khul saka: ${res.message}');
      } catch (e) {
        // Fail hua to Download Manager se bhi hatao, warna baad mein khud dobara chal parta hai
        if (sysId > 0) Bg.sysCancel(sysId);
        if (context.mounted && sysId >= 0) {
          Navigator.of(context, rootNavigator: true).maybePop();
          _snack(context, 'Update fail: ${e.toString().replaceFirst('Exception: ', '')}');
        }
      }
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final ext = Platform.isAndroid ? 'apk' : 'exe';
      final path = '${dir.path}${Platform.pathSeparator}NexGrab-$ver.$ext';
      final f = File(path);
      if (await f.exists()) await f.delete();
      await Api.dio.download(
        url,
        path,
        cancelToken: token,
        options: Options(receiveTimeout: const Duration(minutes: 10)),
        onReceiveProgress: (r, t) => progress.value = t > 0 ? r / t : null,
      );
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
      final res = Platform.isAndroid
          ? await OpenFilex.open(path, type: 'application/vnd.android.package-archive')
          : await OpenFilex.open(path);
      if (res.type != ResultType.done && context.mounted) {
        _snack(context, 'Install nahi khul saka: ${res.message}');
      }
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) return;
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
        _snack(context, 'Update fail: ${Api.errorText(e)}');
      }
    }
  }

  static void _snack(BuildContext c, String m) =>
      ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
}

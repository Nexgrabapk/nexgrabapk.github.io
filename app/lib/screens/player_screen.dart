import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../services/archive_files.dart';
import '../services/bg.dart';
import '../services/settings.dart';
import '../theme.dart';
import 'open_file.dart';

class PlayItem {
  final String source; // file ka raasta ya 127.0.0.1 ka link
  final String title;
  final String? file; // asli file (doosri app mein kholne ke liye)
  final String id; // "wahin se chalao" isi naam se yaad rehta hai
  PlayItem(this.source, this.title, {this.file, String? id}) : id = id ?? file ?? title;
  bool get audio => isAudio(title) || isAudio(file ?? '');
}

/// Kis file ko kahan chhora tha (aakhri 200)
class PlayPos {
  PlayPos._();
  static Map<String, dynamic> _all() {
    try {
      return jsonDecode(Settings.prefs.getString('playpos') ?? '{}') as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  static Duration? of(String id) {
    final s = _all()[id];
    return s is int && s > 0 ? Duration(seconds: s) : null;
  }

  static void set(String id, Duration at, Duration total) {
    if (total.inSeconds < 60) return; // chhoti clips shuru se
    final m = _all()..remove(id);
    if (at.inSeconds > 10 && at < total * 0.95) m[id] = at.inSeconds;
    while (m.length > 200) {
      m.remove(m.keys.first);
    }
    Settings.prefs.setString('playpos', jsonEncode(m));
  }
}

/// App ka apna player (mpv / FFmpeg): MP4, MKV, AVI, WMV, FLV, MP3, FLAC...
/// Double tap: 10 sec aage / peeche. Daba kar rakho: 2x. Upar neeche: awaz (right) / roshni (left). Aage peeche: seek.
class PlayerScreen extends StatefulWidget {
  final List<PlayItem> items;
  final int index;
  final Future<void> Function()? onClose;
  const PlayerScreen({super.key, required this.items, this.index = 0, this.onClose});

  /// Test ke liye: aakhri khula hua player
  static Player? last;

  /// Is phone par mpv ka GL nahi chalta (tasveer nahi banti): video phone ki apni app mein kholo
  static bool noGl = false;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Player p;
  late final VideoController c;
  final video = GlobalKey<VideoState>();
  final _subs = <StreamSubscription>[];
  Timer? _tick;
  late int at = widget.index;
  double? vol, bright;
  String error = '';
  bool noPicture = false; // awaz hai, tasveer nahi ban saki
  BoxFit fit = BoxFit.contain;

  PlayItem get it => widget.items[at.clamp(0, widget.items.length - 1)];
  bool get many => widget.items.length > 1;

  @override
  void initState() {
    super.initState();
    MediaKit.ensureInitialized();
    Bg.screen().then((v) {
      if (!mounted) return;
      setState(() {
        vol = v.$1;
        bright = v.$2;
      });
    });
    _start();
    _tick = Timer.periodic(const Duration(seconds: 5), (_) => _save());
  }

  void _save() => PlayPos.set(it.id, p.state.position, p.state.duration);

  void _start() {
    p = PlayerScreen.last = Player(configuration: const PlayerConfiguration(title: 'NexGrab', logLevel: MPVLogLevel.warn));
    c = VideoController(p);
    final me = p;
    _subs
      ..add(p.stream.log.listen((e) {
        if ((!e.prefix.startsWith('vo') && e.prefix != 'cplayer')) return;
        if (!e.text.contains('GPU context') && !e.text.contains('initializing the selected video_out')) return;
        if (PlayerScreen.noGl && noPicture) return;
        PlayerScreen.noGl = true;
        if (!mounted) return;
        setState(() => noPicture = true);
        if (it.file != null && !it.audio) {
          p.pause();
          openOutside(context, it.file!);
        }
      }))
      ..add(p.stream.error.listen((e) {
        // Chalti video ke chhote warning nahi, sirf jab shuru hi na ho
        if (mounted && me.state.duration == Duration.zero) setState(() => error = e);
      }))
      ..add(p.stream.playlist.listen((l) {
        if (!mounted || l.index == at || l.medias.isEmpty) return;
        setState(() {
          at = l.index;
          error = '';
        });
      }))
      // Agli video khari / leti ho, ya size der se pata chale: screen us ke mutabiq
      ..add(p.stream.height.listen((h) {
        if (full && side == null && (h ?? 0) > 0) _orient();
      }))
      ..add(p.stream.position.listen((d) {
        if (error.isNotEmpty && d > Duration.zero && mounted) setState(() => error = '');
      }));
    p.open(Playlist([for (final i in widget.items) Media(i.source, start: PlayPos.of(i.id))], index: at));
  }

  void _drop() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
  }

  @override
  void dispose() {
    _save();
    _tick?.cancel();
    _drop();
    if (identical(PlayerScreen.last, p)) PlayerScreen.last = null;
    Bg.setBright(-1);
    p.dispose().whenComplete(() => widget.onClose?.call());
    super.dispose();
  }

  // Fullscreen bhi root navigator par hai: list us ke upar khule
  Future<void> _sheet(List<Widget> Function(BuildContext s) rows) => showModalBottomSheet<void>(
        context: Navigator.of(context, rootNavigator: true).context,
        useRootNavigator: true,
        backgroundColor: NX.card,
        isScrollControlled: true,
        builder: (s) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(s).size.height * 0.7),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 8), children: rows(s)),
          ),
        ),
      );

  String _name(String? title, String? lang, String id) {
    final t = [title, lang].where((e) => e != null && e.isNotEmpty).join(' • ');
    return t.isEmpty ? 'Track $id' : t;
  }

  void _tracks() => _sheet((s) {
        final t = p.state.tracks, now = p.state.track;
        final a = t.audio.where((e) => e.id != 'auto' && e.id != 'no').toList();
        return [
          _head('Awaz (audio)'),
          for (final x in a)
            _pick(s, _name(x.title, x.language, x.id), now.audio == x || (now.audio.id == 'auto' && x == a.first), () => p.setAudioTrack(x)),
          _head('Subtitle'),
          _pick(s, 'Band', now.subtitle.id == 'no', () => p.setSubtitleTrack(SubtitleTrack.no())),
          for (final x in t.subtitle.where((e) => e.id != 'auto' && e.id != 'no'))
            _pick(s, _name(x.title, x.language, x.id), now.subtitle == x, () => p.setSubtitleTrack(x)),
        ];
      });

  void _speed() => _sheet((s) => [
        _head('Speed'),
        for (final v in const [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]) _pick(s, '${v}x', p.state.rate == v, () => p.setRate(v)),
        _head('Dohrana'),
        for (final (m, n) in const [
          (PlaylistMode.none, 'Nahi'),
          (PlaylistMode.single, 'Yehi baar baar'),
          (PlaylistMode.loop, 'Poori list baar baar'),
        ])
          _pick(s, n, p.state.playlistMode == m, () => p.setPlaylistMode(m)),
      ]);

  void _list() => _sheet((s) => [
        _head('List (${widget.items.length})'),
        for (final (i, x) in widget.items.indexed)
          ListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            leading: Icon(i == at ? Icons.equalizer_rounded : (x.audio ? Icons.music_note_rounded : Icons.movie_rounded),
                size: 20, color: i == at ? NX.cyan : NX.muted),
            title: Text(x.title,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: i == at ? NX.cyan : null, fontSize: 13)),
            onTap: () {
              Navigator.pop(s);
              _save();
              p.jump(i);
            },
          ),
      ]);

  Widget _head(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2), child: Text(t, style: TextStyle(color: NX.muted, fontSize: 12)));

  Widget _pick(BuildContext s, String t, bool on, VoidCallback f) => ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        title: Text(t),
        trailing: on ? Icon(Icons.check_rounded, color: NX.cyan, size: 18) : null,
        onTap: () {
          f();
          Navigator.pop(s);
        },
      );

  void _fit() {
    fit = switch (fit) { BoxFit.contain => BoxFit.cover, BoxFit.cover => BoxFit.fill, _ => BoxFit.contain };
    video.currentState?.update(fit: fit);
    setState(() {});
  }

  bool full = false;
  bool? side; // user ne khud ghumaya: true = landscape

  bool get _wide => side ?? (p.state.height ?? 0) <= (p.state.width ?? 0);

  Future<void> _full(bool on) async {
    full = on;
    side = null;
    await _orient(); // pehle ghumao, status bar baad mein
    await SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  Future<void> _orient() => SystemChrome.setPreferredOrientations(!full
      ? []
      : _wide
          ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : [DeviceOrientation.portraitUp]);

  /// Fullscreen mein khud ghumao: khari video bhi landscape, aur wapas
  void _turn() {
    side = !_wide;
    _orient();
  }

  Widget _b(IconData i, VoidCallback f) => MaterialCustomButton(icon: Icon(i), iconSize: 22, onPressed: f);

  MaterialVideoControlsThemeData _theme(bool full) => MaterialVideoControlsThemeData(
        seekOnDoubleTap: true,
        speedUpOnLongPress: true,
        speedUpFactor: 2.0,
        seekGesture: true,
        volumeGesture: vol != null,
        brightnessGesture: bright != null,
        initialVolume: vol,
        initialBrightness: bright,
        onVolumeChanged: Bg.setVol,
        onBrightnessChanged: Bg.setBright,
        visibleOnMount: true,
        seekBarPositionColor: NX.cyan,
        seekBarThumbColor: NX.cyan,
        seekBarMargin: EdgeInsets.fromLTRB(16, 0, 16, full ? 52 : 44),
        padding: full ? null : EdgeInsets.zero,
        topButtonBar: [
          if (full)
            Expanded(
              child: Text(it.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14)),
            ),
          if (full) ...[
            _b(Icons.aspect_ratio_rounded, _fit),
            _b(Icons.speed_rounded, _speed),
            _b(Icons.subtitles_rounded, _tracks),
            if (many) _b(Icons.playlist_play_rounded, _list),
          ],
        ],
        bottomButtonBar: [
          const MaterialPositionIndicator(),
          const Spacer(),
          // Kinare par bas fullscreen: size wala button pehle saath tha aur bilkul isi jaisa lagta tha
          if (full) _b(Icons.screen_rotation_rounded, _turn),
          const MaterialFullscreenButton(),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final file = it.file;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        toolbarHeight: 46,
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        titleSpacing: 0,
        title: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, color: Colors.white)),
        actions: [
          IconButton(tooltip: 'Speed / dohrana', icon: const Icon(Icons.speed_rounded, size: 20), onPressed: _speed),
          IconButton(tooltip: 'Awaz / subtitle', icon: const Icon(Icons.subtitles_rounded, size: 20), onPressed: _tracks),
          if (many) IconButton(tooltip: 'List', icon: const Icon(Icons.playlist_play_rounded, size: 23), onPressed: _list),
          if (file != null)
            IconButton(
              tooltip: 'Doosri app mein kholo',
              icon: const Icon(Icons.open_in_new_rounded, size: 19),
              onPressed: () {
                p.pause();
                openOutside(context, file);
              },
            ),
        ],
      ),
      body: SafeArea(
        child: Stack(alignment: Alignment.center, children: [
          MaterialVideoControlsTheme(
            normal: _theme(false),
            fullscreen: _theme(true),
            child: Video(
              key: video,
              controller: c,
              fit: fit,
              fill: Colors.black,
              controls: MaterialVideoControls,
              pauseUponEnteringBackgroundMode: !it.audio, // gaana doosri app mein bhi chalta rahe
              onEnterFullscreen: () => _full(true),
              onExitFullscreen: () => _full(false),
            ),
          ),
          if (it.audio)
            Positioned(top: 60, child: IgnorePointer(child: Icon(Icons.music_note_rounded, size: 96, color: NX.cyan.withValues(alpha: 0.5)))),
          if (noPicture && !it.audio && error.isEmpty)
            Positioned(
              top: 8,
              child: TextButton.icon(
                style: TextButton.styleFrom(backgroundColor: NX.card),
                onPressed: file == null ? null : () => openOutside(context, file),
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
                label: Text(file == null ? 'Tasveer nahi ban rahi: bahar nikaal kar dekhein' : 'Tasveer nahi aa rahi? Doosri app mein kholo'),
              ),
            ),
          if (error.isNotEmpty)
            Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: NX.card, borderRadius: BorderRadius.circular(12)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('Ye file nahi chal saki. Adhoori ya kharab ho sakti hai.\n($error)',
                    textAlign: TextAlign.center, style: TextStyle(color: NX.red, fontSize: 13)),
                if (file != null && File(file).existsSync())
                  TextButton(onPressed: () => openOutside(context, file), child: const Text('Doosri app mein kholo')),
              ]),
            ),
        ]),
      ),
    );
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Pointer, nullptr;
import 'dart:ui' as ui;

import 'package:PiliPlus/plugin/pl_player/ios_native/player_wire.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' show mpv_handle;
import 'package:media_kit/media_kit.dart';
import 'package:synchronized/synchronized.dart';

/// Compatibility facade for the fork's Player = NativePlayer typedef. The
/// inherited PlatformPlayer only holds state, streams and release hooks.
/// The Swift owner is the only code that can use or destroy the mpv pointer.
final class IosMpvPlayer extends PlatformPlayer implements NativePlayer {
  IosMpvPlayer._(this._wire, {required super.configuration});

  static const _channel = MethodChannel('piliplus/native-mpv');
  static final _sessions = <int, IosMpvPlayer>{};
  static int _next = 0;
  final PlayerWire _wire;
  final _properties = <String, String>{};
  final _first = Completer<void>();
  int _source = 0;
  int _seek = 0;
  Future<void>? _disposing;

  int get session => _wire.handle;
  bool get headless =>
      configuration.vo == 'null' && configuration.options?['vid'] == 'no';

  static Future<IosMpvPlayer> audio({
    required Object owner,
    required Map<String, String> options,
  }) => create(
    owner: owner,
    configuration: PlayerConfiguration(
      vo: 'null',
      options: {...options, 'vo': 'null', 'vid': 'no', 'audio-display': 'no'},
    ),
  );
  Future<void> get firstFrame => _first.future;

  static Future<IosMpvPlayer> create({
    required Object owner,
    required PlayerConfiguration configuration,
  }) async {
    final wire = PlayerWire.forOwner(++_next, owner);
    final player = IosMpvPlayer._(wire, configuration: configuration);
    if (_sessions.isEmpty) _channel.setMethodCallHandler(_handle);
    _sessions[wire.handle] = player;
    try {
      await wire.negotiate(_channel, 'mpv');
      final values = await player._send<Map>('open', {
        'options': <String, String>{
          'vo': configuration.vo ?? 'libmpv',
          'demuxer-lavf-o':
              'seg_max_retry=5,strict=experimental,allowed_extensions=ALL,protocol_whitelist=[${configuration.protocolWhitelist.join(',')}]',
          ...?configuration.options,
        },
      });
      if (values == null) throw StateError('无法建立原生会话');
      player._properties.addAll(values.cast<String, String>());
      player.hasAudioLimiter = values['has-alimiter'] == 'yes';
      player.completer.complete();
      configuration.ready?.call();
      return player;
    } on Object {
      try {
        await player.dispose();
      } on Object {
        /* Keep the original error. */
      }
      rethrow;
    }
  }

  static Future<Object?> _handle(MethodCall call) async {
    final event = call.arguments;
    if (call.method != 'event' || event is! Map) return null;
    final player = _sessions[event['session']];
    if (player == null || player.disposed || !player._wire.accept(event)) {
      return null;
    }
    if (event['source'] != null && event['source'] != player._source) {
      return null;
    }
    player._onEvent(event);
    return null;
  }

  Future<T?> _send<T>(String name, [Map<String, Object?> args = const {}]) {
    if (name != 'release') throwIfDisposed();
    return _wire
        .send<T>(_channel, name, args)
        .timeout(const Duration(seconds: 10));
  }

  void _onEvent(Map event) {
    switch (event['event']) {
      case 'snapshot':
        final props = event['properties'];
        if (props is Map) {
          final values = Map<String, String>.from(props);
          if ((event['seek'] as int? ?? 0) < _seek) {
            values
              ..remove('time-pos')
              ..remove('seeking');
          }
          _apply(values);
        }
      case 'rendered':
        if (!_first.isCompleted) _first.complete();
      case 'completed':
        if (!state.completed && event['seek'] == _seek) {
          state.completed = true;
          completedController.add(true);
        }
      case 'error':
        final reason = event['reason'];
        // Reuse the existing recovery categories without exposing libmpv logs.
        errorController.add(switch (reason) {
          'network' => 'Failed to open https://',
          'codec' => 'Could not open codec',
          'renderer' =>
            'Cannot open native output (${event['step']} ${event['code']})',
          'expired401' || 'expired403' || 'expired404' || 'expired410' =>
            'Failed to open https:// (${(reason as String).substring(7)})',
          _ => 'Cannot open media',
        });
    }
  }

  static Duration? _duration(String? seconds) {
    final value = double.tryParse(seconds ?? '');
    if (value == null || !value.isFinite || value < 0 || value > 1e10) {
      return null;
    }
    return Duration(milliseconds: (value * 1000).round());
  }

  static Object? _decode(String? text) {
    if (text == null || text.isEmpty) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  void _apply(Map<String, String> change) {
    _properties.addAll(change);
    if (change['playing'] case final value?) {
      final playing = value == 'yes';
      if (state.playing != playing) {
        state.playing = playing;
        if (playing && state.completed) {
          state.completed = false;
          completedController.add(false);
        }
        playingController.add(playing);
      }
    }
    if (_duration(change['time-pos']) case final position?
        when position != state.position) {
      state.position = position;
      positionController.add(position);
    }
    if (_duration(change['duration']) case final length?
        when length != state.duration) {
      state.duration = length;
      durationController.add(length);
    }
    if (_duration(change['demuxer-cache-time']) case final buffer?
        when buffer != state.buffer) {
      state.buffer = buffer;
      bufferController.add(buffer);
    }
    final buffering =
        _properties['paused-for-cache'] == 'yes' ||
        _properties['seeking'] == 'yes' ||
        (_properties['core-idle'] == 'yes' &&
            state.playing &&
            _properties['eof-reached'] != 'yes');
    if (state.buffering != buffering) {
      state.buffering = buffering;
      bufferingController.add(buffering);
    }
    state.rate = double.tryParse(change['speed'] ?? '') ?? state.rate;
    state.volume = double.tryParse(change['volume'] ?? '') ?? state.volume;
    if (_decode(change['audio-params']) case final Map audio) {
      state.audioParams = AudioParams(
        format: audio['format'],
        sampleRate: audio['samplerate'],
        channels: audio['channels'],
        channelCount: audio['channel-count'],
        hrChannels: audio['hr-channels'],
      );
      audioParamsController.add(state.audioParams);
    }
    if (_decode(change['video-out-params']) case final Map p) {
      final video = VideoParams(
        pixelformat: p['pixelformat'],
        hwPixelformat: p['hw-pixelformat'],
        w: p['w'],
        h: p['h'],
        dw: p['dw'],
        dh: p['dh'],
        aspect: (p['aspect'] as num?)?.toDouble(),
        par: (p['par'] as num?)?.toDouble(),
        colormatrix: p['colormatrix'],
        colorlevels: p['colorlevels'],
        primaries: p['primaries'],
        gamma: p['gamma'],
        sigPeak: (p['sig-peak'] as num?)?.toDouble(),
        light: p['light'],
        chromaLocation: p['chroma-location'],
        rotate: p['rotate'],
        stereoIn: p['stereo-in'],
        averageBpp: p['average-bpp'],
        alpha: p['alpha'],
      );
      state.videoParams = video;
      videoParamsController.add(video);
      final swap = (video.rotate ?? 0) % 180 != 0;
      final w = video.dw ?? video.w ?? 0;
      final h = video.dh ?? video.h ?? 0;
      state
        ..width = swap ? h : w
        ..height = swap ? w : h;
      sizeController.add((state.width, state.height));
    }
    if (_decode(change['track-list']) case final List tracks) {
      _updateTracks(tracks);
    }
    if (change.containsKey('sub-text') ||
        change.containsKey('secondary-sub-text')) {
      state.subtitle = Subtitle(
        getProperty('sub-text'),
        getProperty('secondary-sub-text'),
      );
      subtitleController.add(state.subtitle);
    }
  }

  void _updateTracks(List raw) {
    final video = [VideoTrack.auto(), VideoTrack.no()];
    final audio = [AudioTrack.auto(), AudioTrack.no()];
    final subtitles = [SubtitleTrack.auto(), SubtitleTrack.no()];
    for (final map in raw.whereType<Map>()) {
      final id = map['id'].toString();
      final title = map['title'] as String?;
      final language = map['lang'] as String?;
      final selected = map['selected'] == true;
      switch (map['type']) {
        case 'video':
          video.add(
            VideoTrack(
              id,
              title,
              language,
              selected: selected,
              codec: map['codec'],
              decoder: map['decoder-desc'],
              w: map['demux-w'],
              h: map['demux-h'],
              bitrate: map['demux-bitrate'],
              fps: (map['demux-fps'] as num?)?.toDouble(),
              rotate: map['demux-rotate'],
              image: map['image'],
              albumart: map['albumart'],
            ),
          );
        case 'audio':
          audio.add(
            AudioTrack(
              id,
              title,
              language,
              selected: selected,
              codec: map['codec'],
              decoder: map['decoder-desc'],
              channelscount: map['demux-channel-count'],
              channels: map['demux-channels'],
              samplerate: map['demux-samplerate'],
              bitrate: map['demux-bitrate'],
              audiochannels: map['audio-channels'],
            ),
          );
        case 'sub':
          subtitles.add(
            SubtitleTrack(
              id,
              title,
              language,
              selected: selected,
              codec: map['codec'],
            ),
          );
      }
    }
    state.tracks = Tracks(video: video, audio: audio, subtitle: subtitles);
    state.track = Track(
      video: video.where((t) => t.selected).firstOrNull ?? VideoTrack.no(),
      audio: audio.where((t) => t.selected).firstOrNull ?? AudioTrack.no(),
      subtitle:
          subtitles.where((t) => t.selected).firstOrNull ?? SubtitleTrack.no(),
    );
    tracksController.add(state.tracks);
    trackController.add(state.track);
  }

  @override
  int get handle => -session;
  // The fork declares this field in its public interface. A Swift id is
  // never a C pointer. Attempts by another backend to take ownership fail.
  @override
  Pointer<mpv_handle> get ctx => nullptr;
  @override
  set ctx(Pointer<mpv_handle> value) => throw UnsupportedError('句柄由 iOS 管理');
  @override
  bool disposed = false;
  @override
  bool isShuffleEnabled = false;
  @override
  bool isPlayingStateChangeAllowed = true;
  @override
  bool isBufferingStateChangeAllowed = true;
  @override
  final current = <Media>[];
  @override
  final onLoadHooks = <FutureOr<void> Function()>[];
  @override
  final onUnloadHooks = <FutureOr<void> Function()>[];
  @override
  final lock = Lock();

  @override
  void throwIfDisposed() {
    if (disposed) throw StateError('播放器已释放');
  }

  @override
  Future<void> dispose() {
    if (_disposing case final pending?) return pending;
    disposed = true;
    _sessions.remove(session);
    // Detach CAMetalLayer before Swift frees the handle.
    return _disposing = super.dispose().whenComplete(() async {
      current.clear();
      _properties.clear();
      await _send<bool>('release');
    });
  }

  Future<Map?> performance() async {
    final source = _source;
    final data = await _send<Map>('performance');
    return disposed || source != _source ? null : data;
  }

  Future<void> refresh({bool evidence = false}) async {
    final source = _source;
    final properties = await _send<Map>('snapshot', {'evidence': evidence});
    if (!disposed && source == _source && properties != null) {
      _properties.addAll(properties.cast<String, String>());
    }
  }

  Future<void> preroll({required bool start, bool? mute}) async {
    final values = await _send<Map>('preroll', {'start': start, 'mute': ?mute});
    if (disposed || values == null) throw StateError('预播放状态不可用');
    _properties.addAll(values.cast<String, String>());
    if (getProperty('pause') != (start ? 'no' : 'yes') ||
        (start || mute != null) &&
            getProperty('mute') != (start || mute == true ? 'yes' : 'no')) {
      throw StateError('预播放状态未确认');
    }
  }

  @override
  String getProperty(String property) => _properties[property] ?? '';

  Future<void> _put(String key, String value) async {
    final actual = await _send<String>('set', {'key': key, 'value': value});
    if (!disposed && actual != null && !_privateKeys.contains(key)) {
      _properties[key] = actual;
    }
  }

  static const _privateKeys = {'referrer', 'user-agent', 'http-header-fields'};
  @override
  void setProperty(String property, String value) {
    throwIfDisposed();
    unawaited(
      _put(property, value).catchError((Object _) {
        if (!disposed) errorController.add('播放器属性设置失败');
      }),
    );
  }

  @override
  void setOption(String opt, String value) => setProperty(opt, value);
  @override
  void setMediaHeader({
    String? userAgent,
    String? referer,
    Map<String, String>? headers,
  }) {
    if (userAgent != null) setProperty('user-agent', userAgent);
    if (referer != null) setProperty('referrer', referer);
    if (headers != null) {
      setProperty(
        'http-header-fields',
        headers.entries
            .where((e) => !RegExp(r'[\r\n]').hasMatch(e.key + e.value))
            .map((e) => '${e.key}: ${e.value}'.replaceAll(',', r'\,'))
            .join(','),
      );
    }
  }

  @override
  Future<void> command(List<String> args) async {
    await _send<bool>('command', {'args': args});
  }

  static Map<String, String> _describe(Media media) => {
    'uri': media.uri,
    'options': [
      if (media.start case final start?)
        'start=${(start.inMilliseconds / 1000).toStringAsFixed(3)}',
      if (media.end case final end?)
        'end=${(end.inMilliseconds / 1000).toStringAsFixed(3)}',
      ...?media.extras?.entries.map((entry) => '${entry.key}=${entry.value}'),
    ].join(','),
  };

  void _playlist(int index) {
    state.playlist = Playlist(List.unmodifiable(current), index: index);
    playlistController.add(state.playlist);
  }

  @override
  Future<void> open(
    Playable playable, {
    bool play = true,
    bool synchronized = true,
  }) async {
    throwIfDisposed();
    final list = switch (playable) {
      Media() => Playlist([playable]),
      Playlist() => playable,
    };
    RangeError.checkValidIndex(list.index, list.medias);
    if (current.isNotEmpty) {
      for (final callback in onUnloadHooks.toList()) {
        await callback();
      }
    }
    for (final callback in onLoadHooks.toList()) {
      await callback();
    }
    current
      ..clear()
      ..addAll(list.medias);
    state
      ..completed = false
      ..position = list.medias[list.index].start ?? Duration.zero
      ..duration = Duration.zero
      ..buffer = Duration.zero
      ..buffering = false
      ..playing = false
      ..width = 0
      ..height = 0
      ..audioParams = const AudioParams()
      ..videoParams = const VideoParams()
      ..track = const Track()
      ..tracks = const Tracks()
      ..subtitle = const Subtitle.raw();
    _properties.removeWhere(
      (k, v) => !const {'pause', 'mute', 'volume', 'speed'}.contains(k),
    );
    _seek = 0;
    _playlist(list.index);
    await _send<bool>('load', {
      'items': list.medias.map(_describe).toList(),
      'index': list.index,
      'play': play,
      'source': ++_source,
    });
  }

  @override
  Future<void> replaceSingle(Media media, {bool synchronized = true}) =>
      open(media, play: state.playing);
  @override
  Future<void> stop({bool open = false, bool synchronized = true}) async {
    await command(const ['stop']);
    if (disposed) return;
    current.clear();
    _playlist(0);
    state
      ..playing = false
      ..completed = false
      ..position = Duration.zero
      ..buffering = false;
    playingController.add(false);
    bufferingController.add(false);
    positionController.add(Duration.zero);
  }

  @override
  Future<void> play({bool synchronized = true}) async {
    if (state.completed) await seek(Duration.zero);
    await _put('pause', 'no');
  }

  @override
  Future<void> pause({bool synchronized = true}) => _put('pause', 'yes');
  @override
  Future<void> playOrPause({bool notify = true, bool synchronized = true}) =>
      state.playing ? pause() : play();
  @override
  Future<void> seek(Duration duration, {bool synchronized = true}) async {
    final request = ++_seek;
    final position = duration.isNegative ? Duration.zero : duration;
    await _send<bool>('seek', {
      'position': position.inMilliseconds,
      'seek': request,
    });
    if (disposed || request != _seek) return;
    if (state.completed) {
      state.completed = false;
      completedController.add(false);
    }
    state.position = position;
    positionController.add(position);
  }

  late final bool hasAudioLimiter;
  String? _limiter;

  /// Apply gain on the owning queue. Wait for both acknowledgements before
  /// persisting the setting. In particular a new session has no old filter.
  Future<void> applyGain(double gain, String? limiter) =>
      lock.synchronized(() async {
        throwIfDisposed();
        if (!gain.isFinite || gain < 0 || gain > 3) {
          throw RangeError.range(gain, 0, 3, 'gain');
        }
        final old = _limiter;
        // The iOS video framework omits alimiter. Keep mpv's own gain
        // range instead of failing the entire open on an unknown filter.
        final filter = hasAudioLimiter ? limiter : null;
        if (old != filter) await _put('af', filter ?? '');
        try {
          final target = filter == null ? gain * 100 : 100.0;
          final previous = state.volume;
          await setVolume(target);
          final actual = double.tryParse(getProperty('volume'));
          if (actual == null ||
              !actual.isFinite ||
              (actual - target).abs() > 0.01) {
            await setVolume(previous);
            throw StateError('播放器未确认所选增益');
          }
          _limiter = filter;
        } catch (_) {
          if (!disposed && old != filter) await _put('af', old ?? '');
          rethrow;
        }
      });

  @override
  Future<void> setVolume(double volume, {bool synchronized = true}) async {
    await _put('volume', volume.toString());
    state.volume = double.tryParse(getProperty('volume')) ?? volume;
  }

  @override
  Future<void> setRate(double rate, {bool synchronized = true}) async {
    await _put('speed', rate.toString());
    state.rate = double.tryParse(getProperty('speed')) ?? rate;
  }

  @override
  Future<void> setPitch(double pitch, {bool synchronized = true}) async {
    await _put('audio-pitch-correction', pitch == 1 ? 'yes' : 'no');
    await _put('speed', (state.rate * pitch).toString());
    state.pitch = pitch;
  }

  @override
  Future<void> setAudioDevice(
    AudioDevice audioDevice, {
    bool synchronized = true,
  }) => _put('audio-device', audioDevice.name);
  @override
  List<AudioDevice> getAudioDevices() => [AudioDevice.auto()];
  @override
  Future<void> setVideoTrack(VideoTrack track, {bool synchronized = true}) =>
      _put('vid', track.id);
  @override
  Future<void> setAudioTrack(AudioTrack track, {bool synchronized = true}) =>
      track.uri
      ? command([
          'audio-add',
          track.id,
          'select',
          track.title ?? 'external',
          track.language ?? 'auto',
        ])
      : _put('aid', track.id);
  @override
  Future<void> setSubtitleTrack(
    SubtitleTrack track, {
    bool synchronized = true,
  }) async {
    state.subtitle = const Subtitle.raw();
    subtitleController.add(state.subtitle);
    if (track.uri) {
      await command([
        'sub-add',
        track.id,
        'cached',
        track.title ?? 'external',
        track.language ?? 'auto',
      ]);
    } else {
      await _put('sid', track.id);
    }
  }

  @override
  Future<ui.Image?> screenshot({bool synchronized = true}) async {
    final bytes = await _send<Uint8List>('screenshot');
    if (bytes == null || disposed) return null;
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  @override
  Future<void> add(Media media, {bool synchronized = true}) async {
    final options = _describe(media)['options']!;
    await command([
      'loadfile',
      media.uri,
      'append',
      if (options.isNotEmpty) ...['-1', options],
    ]);
    current.add(media);
    _playlist(state.playlist.index);
  }

  @override
  Future<void> remove(int index, {bool synchronized = true}) async {
    RangeError.checkValidIndex(index, current);
    await command(['playlist-remove', '$index']);
    current.removeAt(index);
    final next = state.playlist.index - (index < state.playlist.index ? 1 : 0);
    _playlist(current.isEmpty ? 0 : next.clamp(0, current.length - 1));
  }

  @override
  Future<void> jump(int index, {bool synchronized = true}) async {
    RangeError.checkValidIndex(index, current);
    await _put('playlist-pos', '$index');
    _playlist(index);
  }

  @override
  Future<void> previous({bool synchronized = true}) async {
    if (state.playlist.index > 0) {
      await jump(state.playlist.index - 1);
    } else if (current.isNotEmpty && state.playlistMode == PlaylistMode.loop) {
      await jump(current.length - 1);
    }
  }

  @override
  Future<void> next({bool synchronized = true}) async {
    if (state.playlist.index + 1 < current.length) {
      await jump(state.playlist.index + 1);
    } else if (current.isNotEmpty && state.playlistMode == PlaylistMode.loop) {
      await jump(0);
    }
  }

  @override
  Future<void> move(int from, int to, {bool synchronized = true}) async {
    RangeError.checkValidIndex(from, current);
    RangeError.checkValidIndex(to, current);
    final selected = current[state.playlist.index];
    await command(['playlist-move', '$from', '${from < to ? to + 1 : to}']);
    current.insert(to, current.removeAt(from));
    _playlist(current.indexOf(selected));
  }

  @override
  Future<void> setPlaylistMode(
    PlaylistMode playlistMode, {
    bool synchronized = true,
  }) async {
    await _put('loop-file', playlistMode == PlaylistMode.single ? 'inf' : 'no');
    await _put(
      'loop-playlist',
      playlistMode == PlaylistMode.loop ? 'inf' : 'no',
    );
    state.playlistMode = playlistMode;
  }

  @override
  Future<void> setShuffle(bool shuffle, {bool synchronized = true}) async {
    if (isShuffleEnabled == shuffle) return;
    await command([shuffle ? 'playlist-shuffle' : 'playlist-unshuffle']);
    isShuffleEnabled = shuffle;
  }
}

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

/// One native view and one initialized, video-disabled mpv player.
/// Never attach alongside a texture controller. Detach before replacing either.
final class IosHdrSurface {
  IosHdrSurface(this._player, {required this.onError});

  static const viewType = 'media_kit_hdr/surface-view';
  static const _channel = MethodChannel('media_kit_hdr/surface');
  static const _timeout = Duration(seconds: 5);

  final NativePlayer _player;
  final void Function(Object) onError;
  StreamSubscription<VideoParams>? _params;
  int? _handle;
  bool _used = false;
  bool _hdrHint = false;
  Future<void>? _detaching;

  bool get _cancelled => _detaching != null || _player.disposed;

  /// Call from onPlatformViewCreated. Success means only that mpv accepted
  /// the host. It does not confirm first frame, display headroom or HDR.
  Future<bool> attach(int viewId, {required bool hardwareDecode}) async {
    if (_used || _cancelled) return false;
    _used = true;
    try {
      final info = await _channel
          .invokeMapMethod<String, Object?>('eligibility')
          .timeout(_timeout);
      if (_cancelled || info?['eligible'] != true) return false;

      // This fork exposes a synchronous address after NativePlayer.create.
      // Register cleanup before sending it to the serial native queue.
      final handle = _player.handle;
      if (handle == 0) return false;
      _handle = handle;
      _player.release.add(detach);
      await _channel
          .invokeMethod<void>('attach', {
            'handle': handle,
            'viewId': viewId,
            'options': [
              ['vo', 'gpu-next'],
              ['gpu-api', 'vulkan'],
              ['gpu-context', 'moltenvk'],
              ['target-colorspace-hint', 'no'],
              ['hwdec', hardwareDecode ? 'videotoolbox' : 'no'],
              // Restore the quality settings disabled by NativePlayer._create
              // for the texture renderer, before the plugin enables video.
              ['scale', 'lanczos'],
              ['dscale', 'hermite'],
              ['dither', 'fruit'],
              ['correct-downscaling', 'yes'],
              ['linear-downscaling', 'yes'],
              ['sigmoid-upscaling', 'yes'],
              ['hdr-compute-peak', 'auto'],
            ],
          })
          .timeout(_timeout);
      if (_cancelled) return false;
      _params = _player.stream.videoParams.listen(_onParams);
      _onParams(_player.state.videoParams);
      return true;
    } on Exception catch (error) {
      final cancelled = _cancelled;
      await detach();
      if (!cancelled) onError(error);
      return false;
    }
  }

  // The pinned fork reports video-out-params, including post-filter gamma.
  void _onParams(VideoParams params) {
    final gamma = params.gamma;
    if (_cancelled || gamma == null || gamma.isEmpty || gamma == 'auto') return;
    final hdr = gamma == 'pq' || gamma == 'hlg';
    if (_hdrHint == hdr) return;
    _hdrHint = hdr;
    unawaited(_setHint(hdr));
  }

  Future<void> _setHint(bool enabled) async {
    try {
      await _channel
          .invokeMethod<void>('setOption', {
            'handle': _handle,
            'name': 'target-colorspace-hint',
            'value': enabled ? 'yes' : 'no',
          })
          .timeout(_timeout);
    } on Exception catch (error) {
      if (!_cancelled) onError(error);
    }
  }

  /// Query after the media tracks are ready. A started output alone does
  /// not prove that a frame has reached the screen.
  Future<bool> awaitVideoOutput() async {
    if (_cancelled || _params == null) return false;
    try {
      final status = await _channel
          .invokeMapMethod<String, bool>('awaitVideoOutput', {
            'handle': _handle,
          })
          .timeout(_timeout);
      return !_cancelled && status?['started'] == true;
    } on Exception catch (error) {
      if (!_cancelled) onError(error);
      return false;
    }
  }

  Future<void> detach() => _detaching ??= _detach();

  Future<void> _detach() async {
    final handle = _handle;
    if (handle == null) return;
    await _params?.cancel();
    _params = null;
    try {
      // Native detach is queued behind pending writes and output polling.
      // Keep the release hook until that queue no longer uses the pointer.
      await _channel.invokeMethod<void>('detach', {'handle': handle});
    } on Exception catch (error) {
      onError(error);
    } finally {
      _handle = null;
      if (!_player.disposed) _player.release.remove(detach);
    }
  }
}

import 'dart:typed_data';

import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';

/// Validates a track's segments before serving bytes. Concurrent first reads
/// share validation. Only the most recently validated prefix is retained.
final class DashSegmentReader {
  DashSegmentReader({
    required this.track,
    required Uint8List firstSegmentPrefix,
    required this._read,
    required this._isCancelled,
  }) : _prefix = firstSegmentPrefix.asUnmodifiableView();

  final Fmp4Track track;
  final Future<Uint8List> Function(int start, int end) _read;
  final bool Function() _isCancelled;
  final Set<int> _confirmed = {0};
  final Map<int, Future<Uint8List>> _inFlight = {};
  int _prefixIndex = 0;
  Uint8List _prefix;

  DashResource resourceAt(int index) {
    return DashResource.reader(
      track.segments[index].length,
      (start, end) => read(index, start, end),
    );
  }

  /// Reads a closed byte range relative to the segment. A range spanning the
  /// cached prefix and a new read is returned in two buffers.
  Future<List<Uint8List>> read(int index, int start, int end) async {
    final segment = track.segments[index];
    if (start < 0 || end < start || end >= segment.length) {
      throw const Fmp4Exception('分片读取范围无效');
    }
    _checkCancelled();
    final prefix = _prefixIndex == index
        ? _prefix
        : _confirmed.contains(index)
        ? null
        : await _ensureValidated(index);
    _checkCancelled();
    if (prefix != null && end < prefix.length) {
      return [Uint8List.sublistView(prefix, start, end + 1)];
    }

    final from = prefix != null && start < prefix.length
        ? prefix.length
        : start;
    final suffix = await _read(segment.start + from, segment.start + end);
    _checkCancelled();
    if (suffix.length != end - from + 1) {
      throw const Fmp4Exception('分片读取长度不符');
    }
    return [
      if (from > start) Uint8List.sublistView(prefix!, start),
      suffix,
    ];
  }

  Future<Uint8List> _ensureValidated(int index) async {
    final pending = _inFlight[index];
    if (pending != null) return pending;

    final validation = _validate(index);
    _inFlight[index] = validation;
    try {
      final prefix = await validation;
      _confirmed.add(index);
      _prefixIndex = index;
      _prefix = prefix;
      return prefix;
    } finally {
      _inFlight.remove(index);
    }
  }

  Future<Uint8List> _validate(int index) async {
    try {
      final result = await validateFmp4Segment(
        track,
        track.segments[index],
        read: _read,
        cancelled: _isCancelled,
      );
      // validateFmp4Segment checks both timestamps against the first segment
      // and the sidx timeline before making the prefix available.
      return result.prefix.asUnmodifiableView();
    } on Fmp4CancelledException {
      throw DashTransportException(DashFailureKind.cancelled, '会话已取消');
    }
  }

  void _checkCancelled() {
    if (_isCancelled()) {
      throw DashTransportException(DashFailureKind.cancelled, '会话已取消');
    }
  }
}

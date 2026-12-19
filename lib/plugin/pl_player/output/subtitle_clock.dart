import 'dart:convert';

/// 一条字幕文本及其生效区间，终点不包含在内。
final class SubtitleCue {
  const SubtitleCue({
    required this.start,
    required this.end,
    required this.text,
  });

  final Duration start;
  final Duration end;
  final String text;
}

/// 重叠与空隙整理后的时间段，供二分查找直接取当前文本。
final class SubtitleSegment {
  const SubtitleSegment({
    required this.start,
    required this.end,
    required this.text,
  });

  final Duration start;
  final Duration end;
  final String text;
}

final class _CueEvent {
  const _CueEvent(this.time, this.index, this.add);

  final Duration time;
  final int index;
  final bool add;
}

/// 解析后的字幕时间轴。查找按时间段二分，不随播放进度扫描全部字幕。
final class SubtitleDocument {
  SubtitleDocument._(this.cues, this._segments);

  final List<SubtitleCue> cues;
  final List<SubtitleSegment> _segments;

  /// Canonical half-open intervals shared by Flutter and iOS.
  Iterable<SubtitleSegment> get segments => _segments;

  static final SubtitleDocument empty = SubtitleDocument._(
    const <SubtitleCue>[],
    const <SubtitleSegment>[],
  );

  bool get isEmpty => _segments.isEmpty;

  /// 支持 VTT、SRT 以及 B 站字幕接口的 JSON 正文。
  factory SubtitleDocument.parse(String source) {
    var text = source;
    if (text.startsWith('\uFEFF')) {
      text = text.substring(1);
    }
    final trimmed = text.trim();
    if (trimmed.isEmpty) return empty;

    List<SubtitleCue> cues;
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      cues = _parseJson(trimmed);
      if (cues.isEmpty) {
        cues = _parseTimedText(text);
      }
    } else {
      cues = _parseTimedText(text);
    }
    if (cues.isEmpty) return empty;

    final indexed = <(int, SubtitleCue)>[
      for (var i = 0; i < cues.length; i++) (i, cues[i]),
    ]..sort((a, b) {
      final byStart = a.$2.start.compareTo(b.$2.start);
      if (byStart != 0) return byStart;
      return a.$1.compareTo(b.$1);
    });
    final sorted = <SubtitleCue>[for (final entry in indexed) entry.$2];
    return SubtitleDocument._(
      List<SubtitleCue>.unmodifiable(sorted),
      _buildSegments(sorted),
    );
  }

  /// 返回 [position] 时刻应显示的字幕；空隙或越界返回 null。
  String? textAt(Duration position) {
    final segments = _segments;
    if (segments.isEmpty || position < segments.first.start) return null;
    var low = 0;
    var high = segments.length - 1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final segment = segments[mid];
      if (position < segment.start) {
        high = mid - 1;
      } else if (position >= segment.end) {
        low = mid + 1;
      } else {
        return segment.text;
      }
    }
    return null;
  }

  static List<SubtitleCue> _parseJson(String source) {
    dynamic decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const <SubtitleCue>[];
    }
    final body = decoded is Map ? decoded['body'] : decoded;
    if (body is! List) return const <SubtitleCue>[];
    final cues = <SubtitleCue>[];
    for (final item in body) {
      if (item is! Map) continue;
      final from = _seconds(item['from']);
      final to = _seconds(item['to']);
      final content = item['content'];
      if (from == null || to == null || content is! String) continue;
      final start = Duration(microseconds: (from * 1000000).round());
      final end = Duration(microseconds: (to * 1000000).round());
      if (start < Duration.zero || end <= start) continue;
      final cleaned = _cleanText(content);
      if (cleaned.isEmpty) continue;
      cues.add(SubtitleCue(start: start, end: end, text: cleaned));
    }
    return cues;
  }

  static double? _seconds(Object? value) {
    final result = switch (value) {
      num v => v.toDouble(),
      String v => double.tryParse(v),
      _ => null,
    };
    if (result == null || !result.isFinite) return null;
    return result;
  }

  static final RegExp _timingPattern = RegExp(
    r'^(?:(\d+):)?(\d{1,2}):(\d{2})[.,](\d{1,3})\s*-->\s*'
    r'(?:(\d+):)?(\d{1,2}):(\d{2})[.,](\d{1,3})',
  );

  static List<SubtitleCue> _parseTimedText(String source) {
    final normalized = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final cues = <SubtitleCue>[];
    for (final block in normalized.split(RegExp(r'\n{2,}'))) {
      final lines = block.split('\n');
      if (lines.isEmpty) continue;
      final first = lines.first.trim().toUpperCase();
      if (first.startsWith('NOTE') ||
          first.startsWith('STYLE') ||
          first.startsWith('REGION')) {
        continue;
      }
      var timingLine = -1;
      RegExpMatch? match;
      for (var i = 0; i < lines.length; i++) {
        final candidate = _timingPattern.firstMatch(lines[i].trim());
        if (candidate != null) {
          timingLine = i;
          match = candidate;
          break;
        }
      }
      if (match == null || timingLine < 0) continue;
      final start = _timestamp(match, 1, 2, 3, 4);
      final end = _timestamp(match, 5, 6, 7, 8);
      if (start == null || end == null || end <= start) continue;
      final text = _cleanText(
        lines.sublist(timingLine + 1).join('\n'),
      );
      if (text.isEmpty) continue;
      cues.add(SubtitleCue(start: start, end: end, text: text));
    }
    return cues;
  }

  static Duration? _timestamp(
    RegExpMatch match,
    int hoursGroup,
    int minutesGroup,
    int secondsGroup,
    int millisGroup,
  ) {
    final hours = int.tryParse(match.group(hoursGroup) ?? '0');
    final minutes = int.tryParse(match.group(minutesGroup) ?? '');
    final seconds = int.tryParse(match.group(secondsGroup) ?? '');
    final millisText = match.group(millisGroup);
    if (hours == null ||
        minutes == null ||
        seconds == null ||
        millisText == null) {
      return null;
    }
    final millis = int.tryParse(millisText.padRight(3, '0'));
    if (millis == null) return null;
    return Duration(
      hours: hours,
      minutes: minutes,
      seconds: seconds,
      milliseconds: millis,
    );
  }

  static String _cleanText(String input) {
    var text = input
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll(RegExp(r'\{\\[^}]*\}'), '')
        .replaceAll(r'\N', '\n')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
    final lines = text.split('\n').map((line) => line.trimRight()).toList();
    while (lines.isNotEmpty && lines.first.trim().isEmpty) {
      lines.removeAt(0);
    }
    while (lines.isNotEmpty && lines.last.trim().isEmpty) {
      lines.removeLast();
    }
    return lines.join('\n').trim();
  }

  static List<SubtitleSegment> _buildSegments(List<SubtitleCue> cues) {
    final events = <_CueEvent>[];
    for (var i = 0; i < cues.length; i++) {
      events
        ..add(_CueEvent(cues[i].start, i, true))
        ..add(_CueEvent(cues[i].end, i, false));
    }
    events.sort((a, b) {
      final byTime = a.time.compareTo(b.time);
      if (byTime != 0) return byTime;
      if (a.add != b.add) return a.add ? 1 : -1;
      return a.index.compareTo(b.index);
    });

    final active = <int>[];
    final segments = <SubtitleSegment>[];
    var i = 0;
    while (i < events.length) {
      final time = events[i].time;
      while (i < events.length && events[i].time == time) {
        final event = events[i++];
        if (event.add) {
          var pos = active.length;
          while (pos > 0 && active[pos - 1] > event.index) {
            pos--;
          }
          active.insert(pos, event.index);
        } else {
          active.remove(event.index);
        }
      }
      if (i >= events.length) break;
      final nextTime = events[i].time;
      if (active.isEmpty || nextTime <= time) continue;
      final text = active.map((index) => cues[index].text).join('\n');
      if (text.isEmpty) continue;
      if (segments.isNotEmpty &&
          segments.last.end == time &&
          segments.last.text == text) {
        segments[segments.length - 1] = SubtitleSegment(
          start: segments.last.start,
          end: nextTime,
          text: text,
        );
      } else {
        segments.add(
          SubtitleSegment(start: time, end: nextTime, text: text),
        );
      }
    }
    return List<SubtitleSegment>.unmodifiable(segments);
  }
}

/// 受控媒体时钟：位置事件对时，事件之间按倍速推进；暂停时停在当前时刻。
final class SubtitleClock {
  SubtitleClock({Duration Function()? now}) : _now = now ?? _systemNow;

  static final Stopwatch _stopwatch = Stopwatch()..start();
  static Duration _systemNow() => _stopwatch.elapsed;

  final Duration Function() _now;

  Duration _anchorPosition = Duration.zero;
  Duration _anchorAt = Duration.zero;
  Duration _offset = Duration.zero;
  double _rate = 1;
  bool _playing = false;

  bool get playing => _playing;
  double get rate => _rate;
  Duration get offset => _offset;

  /// 按最近一次位置事件和倍速推算出的当前媒体时间。
  Duration get mediaPosition {
    if (!_playing) return _anchorPosition;
    final elapsed = _now() - _anchorAt;
    if (elapsed <= Duration.zero) return _anchorPosition;
    return _anchorPosition +
        Duration(microseconds: (elapsed.inMicroseconds * _rate).round());
  }

  /// 用于查字幕的时间。正偏移让字幕延后显示。
  Duration get subtitlePosition => mediaPosition - _offset;

  /// 用播放器的真实位置对时，可同时更新播放状态与倍速。
  void sync(Duration position, {bool? playing, double? rate}) {
    _anchorPosition = position < Duration.zero ? Duration.zero : position;
    _anchorAt = _now();
    if (playing != null) _playing = playing;
    if (rate != null && _rateValid(rate)) _rate = rate;
  }

  /// 切换播放/暂停；暂停时停在当前推算时刻，避免回到旧位置事件。
  void setPlaying(bool playing, {Duration? position}) {
    final next = position ?? mediaPosition;
    _anchorPosition = next < Duration.zero ? Duration.zero : next;
    _anchorAt = _now();
    _playing = playing;
  }

  /// 切换倍速时先锚定当前推算时刻，避免按旧倍速继续外推。
  void setRate(double rate, {Duration? position}) {
    if (!_rateValid(rate)) return;
    final next = position ?? mediaPosition;
    _anchorPosition = next < Duration.zero ? Duration.zero : next;
    _anchorAt = _now();
    _rate = rate;
  }

  void setOffset(Duration offset) {
    _offset = offset;
  }

  static bool _rateValid(double rate) => rate.isFinite && rate > 0;
}

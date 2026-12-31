import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:PiliPlus/models/video/play/url.dart' show Volume;
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:media_kit/media_kit.dart' show Player;

enum AudioNormalization {
  disable('禁用'),
  // ref https://github.com/KRTirtho/spotube/commit/da10ab2e291d4ba4d3082b9a6ae535639fb8f1b7
  dynaudnorm('预设 dynaudnorm', 'dynaudnorm=g=5:f=250:r=0.9:p=0.5'),
  loudnorm('预设 loudnorm', 'loudnorm=I=-16:LRA=11:TP=-1.5'),
  custom('自定义参数'),
  ;

  final String title;
  final String param;
  const AudioNormalization(this.title, [this.param = '']);

  static String getTitleFromConfig(String config) => switch (config) {
    '0' => disable.title,
    '1' => dynaudnorm.title,
    '2' => loudnorm.title,
    standard => '静态均衡（推荐）',
    highDynamic => '高动态均衡',
    _ => config,
  };

  static String getParamFromConfig(String config) => switch (config) {
    '0' || standard || highDynamic => disable.param,
    '1' => dynaudnorm.param,
    '2' => loudnorm.param,
    _ => config,
  };

  static final loudnormRegExp = RegExp('loudnorm=([^,]+)');

  static String parse(Volume? volume, String param) {
    if (volume != null && volume.isNotEmpty) {
      return param.replaceFirstMapped(
        loudnormRegExp,
        (i) =>
            'loudnorm=${volume.format(
              Map.fromEntries(
                i.group(1)!.split(':').map((item) {
                  final parts = item.split('=');
                  return MapEntry(parts[0].toLowerCase(), num.parse(parts[1]));
                }),
              ),
            )}',
      );
    } else {
      return param.replaceFirst(
        loudnormRegExp,
        AudioNormalization.getParamFromConfig(Pref.fallbackNormalization),
      );
    }
  }

  static const standard = '4';
  static const highDynamic = '5';

  static bool isStatic(String config) =>
      config == standard || config == highDynamic;

  static bool get supportsStatic => Platform.isAndroid || Platform.isWindows;

  static String get activeConfig {
    final config = Pref.audioNormalization;
    if (isStatic(config) ? supportsStatic : Platform.isAndroid) return config;
    return '0';
  }
}

/// 一条媒体的固定响度补偿。真峰值余量也约束没有限幅器时的手动放大。
class StaticGain {
  const StaticGain._(this.db, this.headroom);

  static const none = StaticGain._(0, 0);
  final double db;
  final double headroom;

  static StaticGain calculate(Volume? volume, String config) {
    if (volume == null || !AudioNormalization.isStatic(config)) return none;
    final measured = volume.measuredI;
    final threshold = volume.undersizedTargetI;
    final floor = threshold != null && threshold >= -70 && threshold < 0
        ? threshold
        : -28;
    if (!measured.isFinite || measured >= 0 || measured < floor) return none;

    // 忽略无效的目标值，旧缓存可能只有 target_i。
    num? target(num? value) =>
        value != null && value >= -70 && value <= -5 ? value : null;
    final desired = config == AudioNormalization.highDynamic
        ? target(volume.highDynamicTargetI) ?? -18
        : target(volume.normalTargetI) ?? target(volume.targetI) ?? -14;
    final peak = volume.measuredTp;
    final headroom = peak != null && peak.isFinite && peak >= -99
        ? (-1.0 - peak).clamp(0.0, 12.0).toDouble()
        : 0.0;
    return StaticGain._(
      math.min((desired - measured).toDouble(), headroom),
      headroom,
    );
  }
}

/// mpv 音量是三次方曲线。超过 100% 时合并手动和静态增益，避免限幅后再次放大。
class PlaybackVolume {
  const PlaybackVolume._(this.volume, this.gainDb, this.limiter);

  final double volume;
  final double gainDb;
  final String? limiter;

  factory PlaybackVolume(
    double ratio,
    StaticGain gain, {
    required bool hasLimiter,
  }) {
    assert(ratio >= 0);
    if (ratio <= 1) return PlaybackVolume._(ratio * 100, gain.db, null);

    final db = gain.db + 60 * math.log(ratio) / math.ln10;
    if (db <= 0) return PlaybackVolume._(100, db, null);
    // Windows 预编译库没有 alimiter。没有可信真峰值时不额外放大。
    if (!hasLimiter) {
      return PlaybackVolume._(100, math.min(db, gain.headroom), null);
    }

    // 以 0.5 dB 为步长，避免拖动时频繁重建滤镜。level_in 上限为 64，
    // 300% 叠加 +12 dB 时拆出两倍输出增益，并按比例降低限幅阈值。
    final factor = math.pow(10, (db * 2).round() / 40);
    final filter = factor > 64
        ? 'alimiter=level_in=${(factor / 2).toStringAsFixed(3)}:level_out=2:limit=0.5:level=0'
        : 'alimiter=level_in=${factor.toStringAsFixed(3)}:limit=1:level=0';
    return PlaybackVolume._(100, 0, filter);
  }
}

mixin AudioNormalizationMixin {
  bool get enableAudioNormalization => AudioNormalization.activeConfig != '0';
  bool get hasAudioLimiter => !Platform.isWindows;
  bool get supportsVolumeGain => AudioNormalization.supportsStatic;

  StaticGain _gain = StaticGain.none;
  String? _alimiter;
  double _mpvGain = 0;

  Future<void> prepareAudio(
    Player player,
    Map<String, String> extras,
    Volume? volume, {
    required String config,
    required bool hasAudioTrack,
    required double ratio,
  }) {
    _gain = StaticGain.calculate(volume, config);
    if (hasAudioTrack &&
        config != '0' &&
        !AudioNormalization.isStatic(config)) {
      final filter = AudioNormalization.parse(
        volume,
        AudioNormalization.getParamFromConfig(config),
      );
      if (filter.isNotEmpty) extras['lavfi-complex'] = '"[aid1] $filter [ao]"';
    }
    return setVolumeCapped(player, ratio, opening: extras)!;
  }

  // 重试复用原 Media，期间用户可能已经调整过播放器音量。
  void addCurrentGain(Map<String, String> extras) {
    if (supportsVolumeGain) {
      extras['volume-gain'] = _mpvGain.toStringAsFixed(4);
    }
  }

  Future<void>? setVolumeCapped(
    Player? player,
    double ratio, {
    Map<String, String>? opening,
  }) {
    if (player == null) return null;
    final plan = PlaybackVolume(ratio, _gain, hasLimiter: hasAudioLimiter);
    final previous = _mpvGain;
    _mpvGain = plan.gainDb;
    if (opening != null) {
      addCurrentGain(opening);
    } else if (_mpvGain < previous) {
      player.setProperty('volume-gain', _mpvGain.toStringAsFixed(4));
    }

    // 新建播放器或重开媒体时，即使限幅参数相同也要重新应用。
    if (_alimiter != plan.limiter ||
        (opening != null && plan.limiter != null)) {
      player.setProperty('af', plan.limiter ?? '');
      _alimiter = plan.limiter;
    }
    if (opening == null && _mpvGain > previous) {
      player.setProperty('volume-gain', _mpvGain.toStringAsFixed(4));
    }
    return player.setVolume(plan.volume);
  }
}

import 'dart:convert';

import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' show NativePlayer;

const _standard = AudioNormalization.standard;
const _high = AudioNormalization.highDynamic;

Volume _volume(num measured, [num? peak]) => Volume.fromJson({
  'measured_i': measured,
  'measured_tp': ?peak,
});

class _Player extends Fake implements NativePlayer {
  final properties = <String, String>{};
  final writes = <String>[];
  double? volume;

  @override
  void setProperty(String property, String value) {
    writes.add(property);
    properties[property] = value;
  }

  @override
  Future<void> setVolume(double value, {bool synchronized = true}) async {
    volume = value;
  }
}

class _Audio with AudioNormalizationMixin {
  _Audio({this.hasAudioLimiter = true});

  @override
  final bool hasAudioLimiter;

  @override
  bool get supportsVolumeGain => true;

  Future<Map<String, String>> open(
    _Player player,
    Volume? volume, {
    String mode = _standard,
    double ratio = 1,
    bool separate = true,
  }) async {
    final extras = {'cache': 'no'};
    await prepareAudio(
      player,
      extras,
      volume,
      config: mode,
      hasAudioTrack: separate,
      ratio: ratio,
    );
    return extras;
  }
}

void main() {
  group('静态均衡', () {
    test('按目标响度补偿，放大受真峰值和 12 dB 上限约束', () {
      for (final (input, peak, expected) in [
        (-8, -0.2, -6),
        (-14, -1, 0),
        (-20, -9, 6),
        (-20, -2, 1),
        (-20, 0, 0),
        (-20, 1, 0),
        (-28, -30, 12),
        (-35, -18, 0),
      ]) {
        expect(
          StaticGain.calculate(_volume(input, peak), _standard).db,
          expected,
        );
      }
    });

    test('缺失、非数值和无效数据不触发意外放大', () {
      for (final source in [
        null,
        _volume(0, -12),
        _volume(1, -12),
        _volume(-20),
        _volume(-20, -100),
        _volume(double.nan, -12),
        _volume(-20, double.negativeInfinity),
        Volume.fromJson({'measured_i': -20, 'measured_tp': 'unknown'}),
      ]) {
        expect(StaticGain.calculate(source, _standard).db, 0);
      }
      expect(StaticGain.calculate(_volume(-8), _standard).db, -6);
      expect(_volume(-20).toJson().containsKey('measured_tp'), isFalse);
      expect(_volume(-20, 0).toJson()['measured_tp'], 0);
    });

    test('旧缓存的 target_i 仅用于标准模式，高动态目标默认 -18', () {
      final source = Volume.fromCache({
        'measured_i': -20,
        'measured_tp': -9,
        'target_i': -16,
      })!;
      expect(StaticGain.calculate(source, _standard).db, 4);
      expect(StaticGain.calculate(source, _high).db, 2);
      expect(
        Volume.fromCache({'measured_i': -8, 'measured_tp': 0})!.measuredTp,
        0,
      );
    });

    test('多场景目标和保护阈值通过播放接口和离线缓存往返', () {
      final source = PlayUrlModel.fromJson({
        'volume': {
          'measured_i': -20,
          'measured_tp': -10,
          'target_i': -16,
          'multi_scene_args': {
            'normal_target_i': -13,
            'high_dynamic_target_i': -19,
            'undersized_target_i': -24,
          },
        },
      }).volume!;
      final cached = Volume.fromCache(jsonDecode(jsonEncode(source)))!;
      expect(StaticGain.calculate(cached, _standard).db, 7);
      expect(StaticGain.calculate(cached, _high).db, 1);
      final quiet = Volume.fromJson({...cached.toJson(), 'measured_i': -25});
      expect(StaticGain.calculate(quiet, _standard).db, 0);
    });

    test('异常目标和阈值回退到默认值', () {
      final source = Volume.fromJson({
        'measured_i': -20,
        'measured_tp': -10,
        'target_i': 0,
        'multi_scene_args': {
          'normal_target_i': 0,
          'high_dynamic_target_i': -100,
          'undersized_target_i': 0,
        },
      });
      expect(StaticGain.calculate(source, _standard).db, 6);
      expect(StaticGain.calculate(source, _high).db, 2);
    });
  });

  group('换源与音量控制', () {
    test('单文件、DASH、缺数据及直播依次换源，显式复位且不挂动态滤镜', () async {
      final audio = _Audio();
      final player = _Player();
      for (final (source, mode, separate, db) in [
        (_volume(-8), _standard, true, -6),
        (_volume(-20, -10), _high, false, 2),
        (null, _standard, false, 0),
        (_volume(-8), '0', false, 0),
      ]) {
        final extras = await audio.open(
          player,
          source,
          mode: mode,
          separate: separate,
        );
        expect(extras, {'cache': 'no', 'volume-gain': db.toStringAsFixed(4)});
        expect(player.volume, 100);
      }
    });

    test('Android 跨过 100% 时先去掉正增益，再挂限幅，回退时顺序相反', () async {
      final audio = _Audio();
      final player = _Player();
      await audio.open(player, _volume(-20, -10));
      await audio.setVolumeCapped(player, 2);
      expect(player.writes, ['volume-gain', 'af']);
      expect(player.properties['volume-gain'], '0.0000');
      expect(player.properties['af'], startsWith('alimiter=level_in=15.849:'));
      expect(player.volume, 100);
      final retry = <String, String>{};
      audio.addCurrentGain(retry);
      expect(retry['volume-gain'], '0.0000');
      player.writes.clear();
      await audio.setVolumeCapped(player, 0.75);
      expect(player.writes, ['af', 'volume-gain']);
      expect(player.properties['af'], '');
      expect(player.volume, 75);
      audio.addCurrentGain(retry);
      expect(retry['volume-gain'], '6.0000');
    });

    test('降音后手动放大仍为负时无需限幅器', () {
      final plan = PlaybackVolume(
        1.1,
        StaticGain.calculate(_volume(-8), _standard),
        hasLimiter: true,
      );
      expect(plan.gainDb, closeTo(-3.5164, 0.001));
      expect(plan.limiter, isNull);
    });

    test('300% 叠加最大补偿不超滤镜范围，重建播放器重新应用', () async {
      final audio = _Audio();
      for (final player in [_Player(), _Player()]) {
        final extras = await audio.open(player, _volume(-28, -20), ratio: 3);
        expect(extras['volume-gain'], '0.0000');
        final filter = player.properties['af']!;
        expect(filter, endsWith(':level_out=2:limit=0.5:level=0'));
        expect(
          double.parse(filter.split('level_in=').last.split(':').first),
          lessThanOrEqualTo(64),
        );
        await audio.setVolumeCapped(player, 3);
        expect(player.writes, ['af']);
      }
    });

    test('Windows 环境无 alimiter，手动放大不超过峰值余量', () async {
      final audio = _Audio(hasAudioLimiter: false);
      final player = _Player();
      await audio.open(player, _volume(-20, -9));
      await audio.setVolumeCapped(player, 2);
      expect(player.properties, {'volume-gain': '8.0000'});
      expect(player.volume, 100);
      final extras = await audio.open(player, null, ratio: 2);
      expect(extras['volume-gain'], '0.0000');
      expect(player.writes, isNot(contains('af')));
    });

    test('静音换源后解除静音使用新媒体的增益', () async {
      final audio = _Audio();
      final player = _Player();
      await audio.open(player, _volume(-8));
      final extras = await audio.open(player, _volume(-20, -9), ratio: 0);
      expect(player.volume, 0);
      expect(extras['volume-gain'], '6.0000');
      await audio.setVolumeCapped(player, 1);
      expect(player.volume, 100);
      final retry = <String, String>{};
      audio.addCurrentGain(retry);
      expect(retry, {'volume-gain': '6.0000'});
    });

    test('旧动态预设和自定义仍走独立音轨滤镜，清零静态增益', () async {
      final audio = _Audio();
      final player = _Player();
      final source = _volume(-20, -10);
      await audio.open(player, source);
      for (final (mode, filter) in [
        ('1', 'dynaudnorm='),
        ('2', 'loudnorm='),
        ('equalizer=f=100', 'equalizer='),
      ]) {
        final extras = await audio.open(player, source, mode: mode);
        expect(extras['volume-gain'], '0.0000');
        expect(extras['lavfi-complex'], contains(filter));
        expect(
          (await audio.open(
            player,
            source,
            mode: mode,
            separate: false,
          )).containsKey('lavfi-complex'),
          isFalse,
        );
      }
    });
  });
}

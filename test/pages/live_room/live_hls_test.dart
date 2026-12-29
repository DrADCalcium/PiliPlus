import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/codec.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/format.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/stream.dart'
    as live;
import 'package:PiliPlus/models_new/live/live_room_play_info/url_info.dart';
import 'package:PiliPlus/pages/live_room/live_hls.dart';
import 'package:flutter_test/flutter_test.dart';

CodecItem _track({
  String codec = 'avc',
  String base = '/live/index.m3u8?',
  LiveQuality quality = LiveQuality.origin,
  List<UrlInfo>? routes,
}) => CodecItem(
  codecName: codec,
  currentQn: quality,
  acceptQn: const [LiveQuality.origin, LiveQuality.superHD],
  baseUrl: base,
  urlInfo: routes ?? [UrlInfo(host: 'https://one.example.org', extra: 'sig=1')],
);

live.Stream _stream(
  List<CodecItem> tracks, {
  String protocol = 'http_hls',
  String format = 'ts',
}) => live.Stream(
  protocolName: protocol,
  format: [Format(formatName: format, codec: tracks)],
);

void main() {
  test('rejects FLV, unsupported codecs and empty HLS routes', () {
    final streams = liveHlsStreams([
      _stream([_track()], protocol: 'http_stream'),
      _stream([_track()], format: 'flv'),
      _stream([
        _track(codec: 'av1'),
        _track(routes: []),
        _track(base: '/live.flv?next=other.m3u8&'),
        _track(base: '/segment.ts?'),
        _track(base: ''),
      ]),
    ], requested: LiveQuality.origin);
    expect(streams, isEmpty);
  });

  test('retains the exact HTTPS signature and discards invalid hosts', () {
    final track = _track(
      routes: [
        for (final host in [
          '',
          'http://cdn.example.org',
          'https://user@cdn.example.org',
          'https://bad host.example.org',
          'https://cdn.example.org:70000',
        ])
          UrlInfo(host: host, extra: 'sig=a'),
        UrlInfo(
          host: 'https://cdn.example.org',
          extra: 'sig=A%2fb%2BC+z&x=2&x=1',
        ),
      ],
    );
    final streams = liveHlsStreams(
      [
        _stream([track]),
      ],
      requested: LiveQuality.origin,
      cdn: 'https://unknown.example.org',
    );
    final selected = streams.single.format.single.codec.single;
    expect(
      liveHlsUrl(selected, selected.urlInfo.single),
      'https://cdn.example.org/live/index.m3u8?sig=A%2fb%2BC+z&x=2&x=1',
    );
    expect(track.urlInfo, hasLength(6));
  });

  test('prefers a returned CDN without copying a different signature', () {
    final track = _track(
      base: '/live.m3u8',
      routes: [
        UrlInfo(host: 'https://one.example.org', extra: '?sig=one'),
        UrlInfo(host: 'https://two.example.org', extra: '?sig=two'),
      ],
    );
    final streams = liveHlsStreams(
      [
        _stream([track]),
      ],
      requested: LiveQuality.origin,
      cdn: 'https://two.example.org',
    );
    final selected = streams.single.format.single.codec.single;
    expect(
      liveHlsUrl(selected, selected.urlInfo.first),
      'https://two.example.org/live.m3u8?sig=two',
    );
    expect(track.urlInfo.first.host, 'https://one.example.org');
  });

  test('requested quality precedes codec and format preference', () {
    final streams = liveHlsStreams([
      _stream([_track(quality: LiveQuality.superHD)]),
      _stream([_track(codec: 'hevc')], format: 'fmp4'),
    ], requested: LiveQuality.origin);
    final format = streams.single.format.single;
    expect(format.formatName, 'fmp4');
    expect(format.codec.single.codecName, 'hevc');
    expect(format.codec.single.currentQn, LiveQuality.origin);
    expect(format.codec.single.acceptQn, contains(LiveQuality.superHD));
  });

  test('a server-limited stream reports its actual quality', () {
    final streams = liveHlsStreams([
      _stream([_track(quality: LiveQuality.superHD)]),
    ], requested: LiveQuality.origin);
    expect(
      streams.single.format.single.codec.single.currentQn,
      LiveQuality.superHD,
    );
  });
}

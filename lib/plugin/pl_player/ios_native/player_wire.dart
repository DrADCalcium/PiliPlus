import 'package:flutter/services.dart';

/// One page can replace its engine several times. Native handles are unique,
/// while the page id survives reattachment and retries for the same owner.
final class _Page {
  _Page(this.id);
  final int id;
  int generation = 0;
}

final class PlayerWire {
  PlayerWire(this.handle, this.sessionId, this.generation);
  factory PlayerWire.forOwner(int handle, Object owner) {
    final page =
        owner is String || owner is num || owner is bool || owner is Record
        ? _Page(++_nextPage)
        : _pages[owner] ??= _Page(++_nextPage);
    return PlayerWire(handle, page.id, ++page.generation);
  }

  static const version = 2;
  static final _pages = Expando<_Page>();
  static int _nextPage = 0;
  final int handle, sessionId, generation;
  int _command = 0;
  int _event = 0;
  bool _closed = false;

  Map<String, Object?> command(String method, Map<String, Object?> args) {
    if (_closed) throw StateError('播放器会话已关闭');
    final seq = ++_command;
    if (method == 'release') _closed = true;
    return {
      'protocolVersion': version,
      'session': handle,
      'sessionId': sessionId,
      'generation': generation,
      'seq': seq,
      'requestId': seq,
      'method': method,
      'args': args,
    };
  }

  bool _matches(Map raw) =>
      raw['protocolVersion'] == version &&
      raw['session'] == handle &&
      raw['sessionId'] == sessionId &&
      raw['generation'] == generation;

  bool accept(Map raw) {
    final seq = raw['seq'];
    if (_closed ||
        !_matches(raw) ||
        seq is! int ||
        seq <= _event ||
        raw['event'] is! String) {
      return false;
    }
    _event = seq;
    return true;
  }

  Future<void> negotiate(MethodChannel channel, String engine) async {
    final info = await channel
        .invokeMapMethod<String, dynamic>(
          'negotiate',
          {'protocolVersion': version},
        )
        .timeout(const Duration(seconds: 3));
    if (info?['protocolVersion'] != version ||
        info?['capabilities'] is! List ||
        !(info!['capabilities'] as List).contains(engine)) {
      throw StateError('当前原生播放器不支持所需协议或引擎');
    }
  }

  Future<T?> send<T>(
    MethodChannel channel,
    String method,
    Map<String, Object?> args,
  ) async {
    final envelope = command(method, args);
    final reply = await channel.invokeMapMethod<Object?, Object?>(
      'dispatch',
      envelope,
    );
    if (reply == null ||
        !_matches(reply) ||
        reply['requestId'] != envelope['requestId'] ||
        reply['seq'] != envelope['seq']) {
      throw StateError('原生播放器指令回执不匹配');
    }
    if (_closed && method != 'release') return null;
    return reply['value'] as T?;
  }
}

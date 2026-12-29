import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;
import 'package:flutter/services.dart';

/// Session-specific PiP controls and events are owned by SystemPlayerSession.
abstract final class IOSPipHelper {
  static const _channel = MethodChannel('com.example.piliplus/pip');
  static bool isAvailable = false;

  static Future<void> init() async {
    try {
      isAvailable = await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } on PlatformException catch (error) {
      if (kDebugMode) debugPrint('PiP capability check failed: $error');
    } on MissingPluginException {
      isAvailable = false;
    }
  }
}

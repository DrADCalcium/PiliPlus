import AVKit
import Flutter

/// The AVPlayerLayer that owns the video also owns the PiP session.
/// Only device support needs to be queried before there is a session.
final class PipPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "com.example.piliplus/pip",
                                       binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      guard call.method == "isAvailable" else { return result(FlutterMethodNotImplemented) }
      result(AVPictureInPictureController.isPictureInPictureSupported())
    }
  }
}

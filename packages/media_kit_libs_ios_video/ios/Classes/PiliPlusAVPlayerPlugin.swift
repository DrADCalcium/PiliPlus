import Flutter
import UIKit

/// Keep both channels alive for the lifetime of the Flutter engine.
public final class PiliPlusAVPlayerPlugin: NSObject, FlutterPlugin {
  private let player: AVPlayerPlugin
  private let display: AVDisplay

  private init(_ registrar: FlutterPluginRegistrar) {
    let player = AVPlayerPlugin.register(with: registrar)
    let display = AVDisplay(messenger: registrar.messenger()) { [weak player] in
      player?.playbackScreens ?? []
    }
    self.player = player
    self.display = display
    super.init()
    player.windowChanged = { [weak display] in display?.scheduleRefresh() }
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    registrar.publish(PiliPlusAVPlayerPlugin(registrar))
  }
}

#if os(iOS)
  import Flutter
  import UIKit
#elseif os(macOS)
  import Cocoa
  import FlutterMacOS
#endif

/// The class Flutter's generated plugin registrant calls on macOS and iOS.
///
/// Registration creates the surface plugin (`MpvSurfacePlugin`, with its
/// platform's extension), which registers the `media_kit_hdr/surface-view`
/// view factory and the `media_kit_hdr/surface` and
/// `media_kit_hdr/surface/events` channels. The registrar keeps both alive:
/// it retains the view factory, and `publish` makes that explicit. No app
/// code is needed: no `AppDelegate` or `MainFlutterWindow` reference, no
/// window passed in.
public final class MediaKitHdrPlugin: NSObject, FlutterPlugin {
  /// The surface plugin this registration created.
  let surface: MpvSurfacePlugin
  /// The independent AVPlayerLayer path (iOS only, never bound to mpv).
  let system: AnyObject?

  init(surface: MpvSurfacePlugin, system: AnyObject?) {
    self.surface = surface
    self.system = system
    super.init()
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let surface = MpvSurfacePlugin.register(with: registrar)
    #if os(iOS)
      let system: AnyObject? = AVPlayerPlugin.register(with: registrar, surface: surface)
    #else
      let system: AnyObject? = nil
    #endif
    let plugin = MediaKitHdrPlugin(surface: surface, system: system)
    #if os(iOS)
    plugin.surface.connectNativePlayer(registrar)
    #endif
    registrar.publish(plugin)
  }
}

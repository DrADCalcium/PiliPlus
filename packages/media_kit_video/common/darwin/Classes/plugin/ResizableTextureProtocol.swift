#if canImport(Flutter)
  import Flutter
#elseif canImport(FlutterMacOS)
  import FlutterMacOS
#endif

public protocol ResizableTextureProtocol: NSObject, FlutterTexture {
  func resize(_ size: CGSize)
  func resizeSafely(_ size: CGSize) -> CGSize?
  func render(_ size: CGSize)
}

extension ResizableTextureProtocol {
  public func resizeSafely(_ size: CGSize) -> CGSize? {
    resize(size)
    return size
  }
}

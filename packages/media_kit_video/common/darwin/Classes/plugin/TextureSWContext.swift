public class TextureSWContext {
  public let pixelBuffer: CVPixelBuffer

  init?(size: CGSize) {
    guard let buffer = TextureSWContext.createPixelBuffer(size) else { return nil }
    self.pixelBuffer = buffer
  }

  deinit {
    TextureSWContext.disposePixelBuffer(pixelBuffer)
  }

  private static func createPixelBuffer(_ size: CGSize) -> CVPixelBuffer? {
    guard size.width.isFinite, size.height.isFinite,
          size.width > 0, size.height > 0,
          size.width <= CGFloat(Int32.max), size.height <= CGFloat(Int32.max) else {
      return nil
    }
    let attrs =
      [
        kCVPixelBufferMetalCompatibilityKey: true
      ] as CFDictionary

    var pixelBuffer: CVPixelBuffer?
    let cvret = CVPixelBufferCreate(
      kCFAllocatorDefault,
      Int(size.width),
      Int(size.height),
      kCVPixelFormatType_32BGRA,
      attrs,
      &pixelBuffer
    )
    return cvret == kCVReturnSuccess ? pixelBuffer : nil
  }

  private static func disposePixelBuffer(_ pixelBuffer: CVPixelBuffer) {
    // 'CVPixelBufferRelease' is unavailable: Core Foundation objects are
    // automatically memory managed
  }
}

#if os(iOS)
import AVFoundation
import OpenGLES
import UIKit

/// mpv's public render API on iOS exposes OpenGL ES. Render directly into
/// IOSurface-backed pixel buffers for AVSampleBufferDisplayLayer. The driver
/// sees a pool of textures, with no CPU readback or Flutter texture registry.
final class SdrRenderer: MpvFrameSink {
  private typealias Context = OpaquePointer
  private typealias Create = @convention(c) (UnsafeMutablePointer<Context?>, OpaquePointer, UnsafeRawPointer) -> Int32
  private typealias SetCallback = @convention(c) (Context, MpvLibrary.Wake?, UnsafeMutableRawPointer?) -> Void
  private typealias Update = @convention(c) (Context) -> UInt64
  private typealias Render = @convention(c) (Context, UnsafeRawPointer) -> Int32
  private typealias Free = @convention(c) (Context) -> Void
  private typealias GetProc = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>) -> UnsafeMutableRawPointer?

  // mpv_render_param, mpv_opengl_init_params, mpv_opengl_fbo from render_gl.h.
  private struct Param {
    let type: Int32
    let data: UnsafeMutableRawPointer?
    init(_ type: Int32 = 0, _ data: UnsafeMutableRawPointer? = nil) {
      self.type = type
      self.data = data
    }
  }
  private struct GLInit {
    let proc: GetProc
    let userData: UnsafeMutableRawPointer? = nil
  }
  private struct FrameBuffer {
    var fbo: Int32
    let width: Int32
    let height: Int32
    let format: Int32 = 0
  }

  private let queue = DispatchQueue(label: "piliplus.player.sdr", qos: .userInteractive)
  private let signal: DispatchSourceUserDataAdd
  private let gl: EAGLContext
  private let setCallback: SetCallback
  private let update: Update
  private let render: Render
  private let freeContext: Free
  private let display: SdrDisplay
  private let event: ([String: Any]) -> Void
  private var context: Context?
  private var cache: CVOpenGLESTextureCache?
  private var pool: CVPixelBufferPool?
  private var width: Int = 0
  private var height: Int = 0
  private var first = true
  private var failed = false
  private var fbo: GLuint = 0

  init(handle: OpaquePointer, display: SdrDisplay, event: @escaping ([String: Any]) -> Void) throws {
    guard let gl = EAGLContext(api: .openGLES3) ?? EAGLContext(api: .openGLES2) else {
      throw MpvFailure.render
    }
    self.gl = gl
    self.display = display
    self.event = event
    let create: Create = try MpvLibrary.symbol("render_context_create")
    setCallback = try MpvLibrary.symbol("render_context_set_update_callback")
    update = try MpvLibrary.symbol("render_context_update")
    render = try MpvLibrary.symbol("render_context_render")
    freeContext = try MpvLibrary.symbol("render_context_free")
    signal = DispatchSource.makeUserDataAddSource(queue: queue)
    signal.setEventHandler { [weak self] in self?.draw(force: false) }
    signal.resume()
    do {
      try queue.sync {
        guard EAGLContext.setCurrent(gl) else { throw MpvFailure.render }
        defer { EAGLContext.setCurrent(nil) }
        guard CVOpenGLESTextureCacheCreate(nil, nil, gl, nil, &cache) == kCVReturnSuccess else {
          throw MpvFailure.render
        }
        var config = GLInit(proc: { _, name in dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) })
        let status = "opengl".withCString { name in
          withUnsafeMutablePointer(to: &config) { configPointer in
            let params = [Param(1, UnsafeMutableRawPointer(mutating: name)),
                          Param(2, UnsafeMutableRawPointer(configPointer)), Param()]
            return params.withUnsafeBytes { create(&context, handle, $0.baseAddress!) }
          }
        }
        guard status >= 0, let context else { throw MpvFailure.render }
        setCallback(context, { pointer in
          guard let pointer else { return }
          Unmanaged<SdrRenderer>.fromOpaque(pointer).takeUnretainedValue().signal.add(data: 1)
        }, Unmanaged.passUnretained(self).toOpaque())
      }
    } catch {
      close()
      throw error
    }
  }

  func resize(width: Int, height: Int) {
    queue.async { [weak self] in
      guard let self, self.context != nil, !self.failed,
            self.width != width || self.height != height else { return }
      guard (1...8192).contains(width), (1...8192).contains(height) else { return self.fail("size") }
      self.width = width
      self.height = height
      self.pool = nil
      if let cache = self.cache { CVOpenGLESTextureCacheFlush(cache, 0) }
      var settings: [CFString:Any] = [
        kCVPixelBufferWidthKey: width, kCVPixelBufferHeightKey: height,
        kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
        kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any],
        kCVPixelBufferMetalCompatibilityKey: true,
      ]
      #if !targetEnvironment(simulator)
      settings[kCVPixelBufferOpenGLESCompatibilityKey] = true
      settings[kCVPixelBufferIOSurfaceOpenGLESFBOCompatibilityKey] = true
      #endif
      let status = CVPixelBufferPoolCreate(nil, nil, settings as CFDictionary, &self.pool)
      guard status == kCVReturnSuccess else { return self.fail("pool", status) }
      self.draw(force: true)
    }
  }

  func close() {
    signal.cancel()
    queue.sync {
      EAGLContext.setCurrent(gl)
      defer { EAGLContext.setCurrent(nil) }
      if let context {
        setCallback(context, nil, nil)
        freeContext(context)
        self.context = nil
      }
      if fbo != 0 { glDeleteFramebuffers(1, &fbo) }
      pool = nil
      if let cache { CVOpenGLESTextureCacheFlush(cache, 0) }
      cache = nil
    }
  }

  private func fail(_ step: String, _ status: Int32 = 0) {
    if !failed {
      event(["event":"error", "reason":"renderer", "step":step, "code":Int(status)])
    }
    failed = true
  }

  #if targetEnvironment(simulator)
  private func readSimulatedFrame(_ buffer: CVPixelBuffer) -> Bool {
    guard CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { return false }
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let stride = CVPixelBufferGetBytesPerRow(buffer)
    guard let address = CVPixelBufferGetBaseAddress(buffer), stride >= width * 4 else { return false }
    glBindFramebuffer(GLenum(GL_FRAMEBUFFER), fbo)
    glPixelStorei(GLenum(GL_PACK_ALIGNMENT), 4)
    glReadPixels(0, 0, GLsizei(width), GLsizei(height), GLenum(GL_RGBA),
                 GLenum(GL_UNSIGNED_BYTE), address)
    guard glGetError() == GLenum(GL_NO_ERROR) else { return false }
    // Expand tightly packed RGBA rows in place, from the end to avoid overlap.
    let bytes = address.assumingMemoryBound(to: UInt8.self)
    for y in (0..<height).reversed() {
      let row = bytes.advanced(by: stride * y)
      if stride != width * 4 { memmove(row, bytes.advanced(by: width * 4 * y), width * 4) }
      for x in 0..<width {
        let i = x * 4
        let red = row[i]
        row[i] = row[i + 2]
        row[i + 2] = red
      }
    }
    return true
  }
  #endif

  private func draw(force: Bool) {
    guard let context, let cache, !failed else { return }
    guard EAGLContext.setCurrent(gl) else { return fail("context") }
    defer { EAGLContext.setCurrent(nil) }
    let flags = update(context)
    guard let pool, force || flags & 1 != 0 else { return }
    let limit = [kCVPixelBufferPoolAllocationThresholdKey: 6] as CFDictionary
    var buffer: CVPixelBuffer?
    let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, limit, &buffer)
    if status == kCVReturnWouldExceedAllocationThreshold {
      CVOpenGLESTextureCacheFlush(cache, 0)
      return
    }
    guard status == kCVReturnSuccess, let buffer else { return fail("buffer", status) }
    var texture: CVOpenGLESTexture?
    let target = GLenum(GL_TEXTURE_2D)
    let cv = CVOpenGLESTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, target,
      GLint(GL_RGBA), GLsizei(width), GLsizei(height), GLenum(GL_BGRA),
      GLenum(GL_UNSIGNED_BYTE), 0, &texture)
    var textureName: GLuint = 0
    if cv == kCVReturnSuccess, let texture {
      textureName = CVOpenGLESTextureGetName(texture)
      glBindTexture(target, textureName)
    } else {
      #if targetEnvironment(simulator)
      // Some simulator runtimes reject IOSurface interop even for BGRA8.
      // Exercise the actual mpv renderer and display layer there as well.
      guard cv == kCVReturnPixelBufferNotOpenGLCompatible else { return fail("texture", cv) }
      glGenTextures(1, &textureName)
      glBindTexture(target, textureName)
      glTexImage2D(target, 0, GL_RGBA, GLsizei(width), GLsizei(height), 0, GLenum(GL_RGBA),
                   GLenum(GL_UNSIGNED_BYTE), nil)
      #else
      return fail("texture", cv)
      #endif
    }
    glTexParameteri(target, GLenum(GL_TEXTURE_MIN_FILTER), GL_LINEAR)
    glTexParameteri(target, GLenum(GL_TEXTURE_MAG_FILTER), GL_LINEAR)
    glTexParameteri(target, GLenum(GL_TEXTURE_WRAP_S), GL_CLAMP_TO_EDGE)
    glTexParameteri(target, GLenum(GL_TEXTURE_WRAP_T), GL_CLAMP_TO_EDGE)
    if fbo == 0 { glGenFramebuffers(1, &fbo) }
    glBindFramebuffer(GLenum(GL_FRAMEBUFFER), fbo)
    glFramebufferTexture2D(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), target,
                           textureName, 0)
    glBindTexture(target, 0)
    defer {
      glBindFramebuffer(GLenum(GL_FRAMEBUFFER), fbo)
      glFramebufferTexture2D(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), target, 0, 0)
      glBindFramebuffer(GLenum(GL_FRAMEBUFFER), 0)
      #if targetEnvironment(simulator)
      if texture == nil { glDeleteTextures(1, &textureName) }
      #endif
      withExtendedLifetime(texture) {}
    }
    let state = glCheckFramebufferStatus(GLenum(GL_FRAMEBUFFER))
    guard state == GLenum(GL_FRAMEBUFFER_COMPLETE) else { return fail("fbo", Int32(bitPattern: state)) }
    var frame = FrameBuffer(fbo: Int32(bitPattern: fbo), width: Int32(width), height: Int32(height))
    let code = withUnsafeMutablePointer(to: &frame) { ptr in
      [Param(3, UnsafeMutableRawPointer(ptr)), Param()].withUnsafeBytes { render(context, $0.baseAddress!) }
    }
    guard code >= 0 else { return fail("render", code) }
    #if targetEnvironment(simulator)
    if texture == nil {
      guard readSimulatedFrame(buffer) else { return fail("simulator-copy") }
      if first { event(["event": "simulatorCopy"]) }
    }
    #endif
    glFlush()
    display.submit(buffer)
    if first {
      first = false
      event(["event":"rendered"])
    }
  }
}
#endif

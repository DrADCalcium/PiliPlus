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
        glGenFramebuffers(1, &fbo)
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
      guard (1...8192).contains(width), (1...8192).contains(height) else { return self.fail() }
      self.width = width
      self.height = height
      self.pool = nil
      if let cache = self.cache { CVOpenGLESTextureCacheFlush(cache, 0) }
      let settings: [CFString:Any] = [
        kCVPixelBufferWidthKey: width, kCVPixelBufferHeightKey: height,
        kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
        kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any],
        kCVPixelBufferOpenGLESCompatibilityKey: true,
      ]
      guard CVPixelBufferPoolCreate(nil, nil, settings as CFDictionary, &self.pool) == kCVReturnSuccess
      else { return self.fail() }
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

  private func fail() {
    if !failed { event(["event":"error", "reason":"renderer"]) }
    failed = true
  }

  private func draw(force: Bool) {
    guard let context, let cache, !failed else { return }
    guard EAGLContext.setCurrent(gl) else { return fail() }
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
    guard status == kCVReturnSuccess, let buffer else { return fail() }
    var texture: CVOpenGLESTexture?
    let target = GLenum(GL_TEXTURE_2D)
    guard CVOpenGLESTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, target,
      GLint(GL_RGBA), GLsizei(width), GLsizei(height), GLenum(GL_BGRA),
      GLenum(GL_UNSIGNED_BYTE), 0, &texture) == kCVReturnSuccess, let texture else { return fail() }
    glBindFramebuffer(GLenum(GL_FRAMEBUFFER), fbo)
    glFramebufferTexture2D(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), target,
                           CVOpenGLESTextureGetName(texture), 0)
    defer {
      glFramebufferTexture2D(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), target, 0, 0)
      glBindFramebuffer(GLenum(GL_FRAMEBUFFER), 0)
      withExtendedLifetime(texture) {}
    }
    guard glCheckFramebufferStatus(GLenum(GL_FRAMEBUFFER)) == GLenum(GL_FRAMEBUFFER_COMPLETE)
    else { return fail() }
    var frame = FrameBuffer(fbo: Int32(bitPattern: fbo), width: Int32(width), height: Int32(height))
    let code = withUnsafeMutablePointer(to: &frame) { ptr in
      [Param(3, UnsafeMutableRawPointer(ptr)), Param()].withUnsafeBytes { render(context, $0.baseAddress!) }
    }
    guard code >= 0 else { return fail() }
    glFlush()
    display.submit(buffer)
    if first {
      first = false
      event(["event":"rendered"])
    }
  }
}
#endif

import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

enum MpvFailure: Error {
  case option(String, Int32), observe(String), missingSymbol(String), initialize, unsupported, property, command, closed, render
}

/// Public libmpv client ABI. Use the single copy of Mpv.framework already
/// shipped with the app. Loading symbols on demand also lets a legacy build
/// start if the native engine cannot be initialized.
final class MpvLibrary {
  typealias Handle = OpaquePointer
  typealias CString = UnsafePointer<CChar>
  typealias Create = @convention(c) () -> Handle?
  typealias Version = @convention(c) () -> UInt
  typealias Initialize = @convention(c) (Handle) -> Int32
  typealias Set = @convention(c) (Handle, CString, CString) -> Int32
  typealias Read = @convention(c) (Handle, CString) -> UnsafeMutablePointer<CChar>?
  typealias Free = @convention(c) (UnsafeMutableRawPointer) -> Void
  typealias Command = @convention(c) (Handle, UnsafePointer<CString?>) -> Int32
  typealias Observe = @convention(c) (Handle, UInt64, CString, Int32) -> Int32
  typealias LogLevel = @convention(c) (Handle, CString) -> Int32
  typealias Wait = @convention(c) (Handle, Double) -> UnsafeRawPointer?
  typealias Wake = @convention(c) (UnsafeMutableRawPointer?) -> Void
  typealias Callback = @convention(c) (Handle, Wake?, UnsafeMutableRawPointer?) -> Void
  typealias Destroy = @convention(c) (Handle) -> Void

  // mpv_event / mpv_event_end_file / mpv_event_log_message (client.h).
  // Darwin and the portable test runner are both 64-bit, little endian.
  struct Event {
    let id: Int32
    let error: Int32
    let observer: UInt64
    let data: UnsafeRawPointer?
  }
  struct End { let reason: Int32; let error: Int32 }
  struct Log { let prefix: CString?; let level: CString?; let message: CString? }

  #if os(Linux)
  static let image = dlopen("libmpv.so.2", RTLD_NOW | RTLD_LOCAL)
  #else
  static let image = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
  #endif

  static func symbol<T>(_ name: String) throws -> T {
    guard let image, let symbol = dlsym(image, "mpv_" + name) else { throw MpvFailure.missingSymbol(name) }
    return unsafeBitCast(symbol, to: T.self)
  }

  /// The pinned iOS avfilter is a smaller build than the desktop library.
  /// Never install a non-existent filter, even on an audio-only session.
  static let hasAudioLimiter: Bool = {
    typealias Lookup = @convention(c) (CString) -> OpaquePointer?
    guard let image, let lookup = dlsym(image, "avfilter_get_by_name") else { return false }
    return unsafeBitCast(lookup, to: Lookup.self)("alimiter") != nil
  }()

  let create: Create
  let version: Version
  let initialize: Initialize
  let setOption: Set
  let setProperty: Set
  let read: Read
  let free: Free
  let run: Command
  let observe: Observe
  let log: LogLevel
  let wait: Wait
  let wakeup: Callback
  let destroy: Destroy

  init() throws {
    guard MemoryLayout<Event>.size == 24, MemoryLayout<Log>.size == 24 else {
      throw MpvFailure.unsupported
    }
    create = try Self.symbol("create")
    version = try Self.symbol("client_api_version")
    initialize = try Self.symbol("initialize")
    setOption = try Self.symbol("set_option_string")
    setProperty = try Self.symbol("set_property_string")
    read = try Self.symbol("get_property_string")
    free = try Self.symbol("free")
    run = try Self.symbol("command")
    observe = try Self.symbol("observe_property")
    log = try Self.symbol("request_log_messages")
    wait = try Self.symbol("wait_event")
    wakeup = try Self.symbol("set_wakeup_callback")
    destroy = try Self.symbol("terminate_destroy")
    guard version() >> 16 == 2 else { throw MpvFailure.unsupported }
  }

  func string(_ handle: Handle, _ name: String) -> String {
    guard let value = read(handle, name) else { return "" }
    defer { free(value) }
    return String(validatingUTF8: value) ?? ""
  }

  /// Never interpolate a path or user value into an mpv command line.
  func command(_ handle: Handle, _ args: [String]) throws {
    guard !args.isEmpty, args.count <= 64,
          args.allSatisfy({ !$0.utf8.contains(0) && $0.utf8.count < 4 << 20 }) else {
      throw MpvFailure.command
    }
    let buffer = args.map { strdup($0) }
    defer {
      for ptr in buffer {
        #if canImport(Darwin)
        Darwin.free(ptr)
        #else
        Glibc.free(ptr)
        #endif
      }
    }
    guard !buffer.contains(where: { $0 == nil }) else { throw MpvFailure.command }
    let list: [CString?] = buffer.map { CString($0) } + [nil]
    guard run(handle, list) >= 0 else { throw MpvFailure.command }
  }
}

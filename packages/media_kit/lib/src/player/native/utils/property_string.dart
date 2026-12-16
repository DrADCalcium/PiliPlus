import 'dart:ffi';

import 'package:media_kit/ffi/ffi.dart';

/// Keeps caller-owned names and libmpv-owned values in separate scopes.
/// A missing property keeps the existing empty-string result.
String readMpvPropertyString(
  String property, {
  required Pointer<Uint8> Function(Pointer<Uint8>) read,
  required void Function(Pointer<Void>) releaseValue,
  Allocator allocator = malloc,
}) {
  final name = property.toNativeUtf8(allocator: allocator);
  try {
    final value = read(name);
    if (value == nullptr) return '';
    try {
      return value.toDartString();
    } finally {
      releaseValue(value.cast());
    }
  } finally {
    allocator.free(name);
  }
}

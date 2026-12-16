import 'dart:ffi';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/ffi/ffi.dart';
// Test the helper used by NativePlayer.getProperty without loading libmpv.
// ignore: implementation_imports
import 'package:media_kit/src/player/native/utils/property_string.dart';

class _TrackingAllocator implements Allocator {
  final live = <int>{};
  int allocations = 0;
  int releases = 0;

  @override
  Pointer<T> allocate<T extends NativeType>(int byteCount, {int? alignment}) {
    final pointer = malloc.allocate<T>(byteCount, alignment: alignment);
    live.add(pointer.address);
    allocations++;
    return pointer;
  }

  @override
  void free(Pointer pointer) {
    expect(live.remove(pointer.address), isTrue, reason: 'free exactly once');
    releases++;
    malloc.free(pointer);
  }
}

void main() {
  test(
    'missing properties release every name and never release a null value',
    () {
      final allocator = _TrackingAllocator();
      for (var i = 0; i < 100000; i++) {
        expect(
          readMpvPropertyString(
            'video-params/hw-pixelformat',
            read: (name) {
              expect(name.toDartString(), 'video-params/hw-pixelformat');
              return nullptr;
            },
            releaseValue: (_) => fail('null value must not be released'),
            allocator: allocator,
          ),
          '',
        );
      }
      expect(allocator.allocations, 100000);
      expect(allocator.releases, 100000);
      expect(allocator.live, isEmpty);
    },
  );

  test('successful value uses its own release function exactly once', () {
    final allocator = _TrackingAllocator();
    final value = 'videotoolbox'.toNativeUtf8();
    var freed = 0;
    expect(
      readMpvPropertyString(
        'hwdec-current',
        read: (_) => value,
        releaseValue: (pointer) {
          expect(pointer.address, value.address);
          freed++;
          malloc.free(pointer);
        },
        allocator: allocator,
      ),
      'videotoolbox',
    );
    expect(freed, 1);
    expect(allocator.releases, 1);
    expect(allocator.live, isEmpty);
  });

  test('read exception releases the property name', () {
    final allocator = _TrackingAllocator();
    expect(
      () => readMpvPropertyString(
        'missing',
        read: (_) => throw StateError('read failed'),
        releaseValue: (_) => fail('no value allocated'),
        allocator: allocator,
      ),
      throwsStateError,
    );
    expect(allocator.releases, 1);
    expect(allocator.live, isEmpty);
  });

  test('UTF-8 conversion failure releases both allocations', () {
    final allocator = _TrackingAllocator();
    final value = malloc<Uint8>(2);
    value[0] = 0xff;
    value[1] = 0;
    var freed = 0;
    expect(
      () => readMpvPropertyString(
        'bad-string',
        read: (_) => value,
        releaseValue: (pointer) {
          freed++;
          malloc.free(pointer);
        },
        allocator: allocator,
      ),
      throwsFormatException,
    );
    expect(freed, 1);
    expect(allocator.releases, 1);
    expect(allocator.live, isEmpty);
  });
}

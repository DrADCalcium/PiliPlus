# PiliPlus local patch

Runtime sources and license come from bggRGjQaUbCoE/media-kit at
`85f0a69ea66b100882b27a3375c72e5155375343`, package version 1.2.5.
Examples and development overrides are omitted. Darwin common sources retain
the upstream symbolic links.

iOS texture allocation is made fallible. A replacement buffer pool is built
before replacing the working pool. Failed sizes are suppressed until another
size request. Rendering and Flutter rectangle updates use the allocated size.
The software texture pool, resize acknowledgement and texture locking are
shared with macOS. Its hardware pool allocation implementation is unchanged.
The worker serializes rendering and resizing. The outer lock protects pool
replacement against Flutter reads while the manager locks ready-buffer swaps.
The Dart SimpleVideo widget accepts an optional intrinsic size for layout.
The subtitle widget documentation closes an upstream template directive.
Android, Windows, Linux and web runtime code is unchanged.

The application's fixed SDR sizing experiment is disabled by default. These
native changes require an Xcode build and device validation before rollout.

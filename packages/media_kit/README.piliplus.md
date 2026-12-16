# PiliPlus local patch

Runtime sources and license are copied from My-Responsitories/media-kit at
`73771ec38176be2d984a3049c28177bce23b54a0`, package `media_kit` version 1.1.11.
Examples, screenshots and upstream tests are omitted.

The property string helper releases the property name on missing values and
exceptions, and releases returned strings with `mpv_free`. Property writes also
use exception-safe cleanup. No playback defaults or versions are changed.

Allocation ownership tests live in the application at
`test/plugin/pl_player/mpv_property_memory_test.dart`.
To update this copy, compare against this pinned revision and retain the tests.

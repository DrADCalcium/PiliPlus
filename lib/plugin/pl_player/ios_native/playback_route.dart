import 'package:flutter/widgets.dart';

/// A covered detail page stays mounted, but its iOS player is shared with the
/// next page. didPopNext runs before that page and its platform views dispose.
final class IosPlaybackRoute {
  IosPlaybackRoute(this.page);

  final Route<dynamic> page;
  Future<dynamic>? _exit;
  int _revision = 0;
  bool _covered = false;

  /// A second push during a pop must not replace the original play/pause
  /// snapshot with the state of the outgoing player.
  bool cover(Route<dynamic>? next) {
    ++_revision;
    _exit = next is TransitionRoute<dynamic> && !identical(next, page)
        ? next.completed
        : null;
    final first = !_covered;
    _covered = true;
    return first;
  }

  Future<void> resume(VoidCallback restore) async {
    if (!_covered) return;
    final revision = ++_revision;
    final exit = _exit;
    if (exit != null) {
      await exit;
    } else {
      await WidgetsBinding.instance.endOfFrame;
    }
    // A dialog above the returning page does not send another didPopNext
    // through the app's GetPageRoute observer. A new page invalidates the
    // revision in cover(), while removal invalidates the route itself.
    if (_revision != revision || !page.isActive) return;
    _exit = null;
    _covered = false;
    restore();
  }

  void dispose() {
    ++_revision;
    _covered = false;
    _exit = null;
  }

  /// The old AVPlayer may still be attached while its replacement is queued.
  /// Only the newest request can be cancelled, even during that overlap.
  static bool canCancel({
    required Object owner,
    required Object? openingOwner,
    required Object? systemOwner,
  }) => identical(owner, openingOwner ?? systemOwner);
}

import 'package:PiliPlus/common/widgets/flutter/text_field/controller.dart'
    show RichTextItem;
import 'package:flutter/widgets.dart';

/// A compose result is a one-shot reply, never part of a replay snapshot.
class IosVideoDraft {
  const IosVideoDraft(this.text, this.style);
  final String text;
  final ({int mode, int fontSize, Color color}) style;

  /// The transport is invoked once per explicit confirmation. Keeping the
  /// editor in this loop also lets cancellation and page changes end a retry.
  static Future<T?> compose<T extends Object>({
    required bool Function() active,
    required bool Function() isVip,
    required Future<Map?> Function() edit,
    required void Function(IosVideoDraft) save,
    required Future<T?> Function(IosVideoDraft) publish,
    required VoidCallback onError,
  }) async {
    while (active()) {
      final result = await edit();
      if (!active() || result == null) return null;
      final draft = read(result, vip: isVip());
      if (draft == null) return null;
      save(draft);
      if (result['action'] != 'send' || draft.text.trim().isEmpty) return null;
      try {
        final value = await publish(draft);
        if (!active()) return null;
        if (value != null) return value;
      } catch (_) {
        if (active()) onError();
      }
    }
    return null;
  }

  static IosVideoDraft? read(Map response, {required bool vip}) {
    final value = response['text'];
    final mode = response['mode'];
    final size = response['size'];
    final color = response['color'];
    if (value is! String ||
        value.characters.length > 100 ||
        mode is! int ||
        !const [1, 4, 5].contains(mode) ||
        size is! int ||
        (size != 18 && size != 25) ||
        color is! int ||
        (color != 0 && (color < 0xff000000 || color > 0xffffffff))) {
      return null;
    }
    return IosVideoDraft(value, (
      mode: mode,
      fontSize: size,
      color: Color(color == 0 && !vip ? 0xffffffff : color),
    ));
  }
}

class IosLiveDraft {
  IosLiveDraft(this.items);
  final List<RichTextItem>? items;
  RichTextItem? get mention => items?.where((e) => e.type == .at).lastOrNull;
  String get text =>
      items?.where((e) => e.type != .at).map((e) => e.rawText).join() ?? '';

  /// Only an existing reply token may supply the destination. Typed @text
  /// must not become a reply or change the user id of an existing reply.
  List<RichTextItem>? revise(String value, {required bool keepMention}) {
    final reply = keepMention ? mention : null;
    if (value == text && identical(reply, mention)) return items;
    if (value.isEmpty && reply == null) return null;
    final start = reply?.text.length ?? 0;
    return [
      if (reply != null)
        RichTextItem.fromStart(
          reply.text,
          type: .at,
          rawText: reply.rawText,
          id: reply.id,
        ),
      if (value.isNotEmpty)
        RichTextItem(
          text: value,
          range: TextRange(start: start, end: start + value.length),
        ),
    ];
  }
}

import 'package:PiliPlus/models_new/live/live_superchat/item.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/library.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/menu.dart';
import 'package:PiliPlus/utils/color_utils.dart';
import 'package:PiliPlus/utils/date_utils.dart';

/// Send only visible fields. Reporting metadata and the original JSON stay
/// with the live room, including when a platform view is remounted.
PlayerFields iosSuperChat(
  SuperChatItem item, {
  required double width,
  required double scale,
  required double opacity,
}) {
  int? color(String? raw, {bool medal = false}) {
    if (raw == null ||
        !RegExp(r'^#[\da-fA-F]{6}([\da-fA-F]{2})?$').hasMatch(raw)) {
      return null;
    }
    if (medal && raw.length == 9) {
      return ColourUtils.parseMedalColor(raw).toARGB32();
    }
    return ColourUtils.parse2Int(raw);
  }

  final author = item.userInfo;
  final medal = item.medalInfo;
  return {
    'id': item.id,
    'end': item.expired ? 0 : item.endTime,
    'width': width,
    'scale': scale,
    'opacity': opacity,
    'name': author.uname,
    'avatar': ?iosLibraryCover(author.face),
    'frame': ?iosLibraryCover(author.faceFrame),
    'wallpaper': ?iosLibraryCover(item.backgroundImage),
    'price': '￥${item.price}',
    'date': DateFormatUtils.format(
      item.startSime,
      format: DateFormatUtils.longFormatDs,
    ),
    'message': item.message,
    'nameColor': ?color(author.nameColor),
    'textColor': ?color(item.messageFontColor),
    'top': ?color(item.backgroundColor),
    'bottom': ?color(item.backgroundBottomColor),
    if (medal != null) ...{
      'medal': '${medal.name ?? ''} ${medal.level ?? ''}',
      'badge': ?color(medal.v2MedalColorStart, medal: true),
      'badgeText': ?color(medal.v2MedalColorText, medal: true),
    },
  };
}

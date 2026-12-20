import 'package:PiliPlus/models_new/live/live_medal_wall/uinfo_medal.dart';
import 'package:PiliPlus/models_new/live/live_superchat/item.dart';
import 'package:PiliPlus/models_new/live/live_superchat/user_info.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/super_chat.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('A live card only carries public artwork and visible fields', () {
    final item = SuperChatItem(
      id: 9223372036854775806,
      uid: 100,
      price: 50,
      roomid: 123,
      backgroundColor: '#aabbcc',
      backgroundBottomColor: 'invalid',
      backgroundPriceColor: '',
      backgroundImage: 'file:///private/local/path',
      messageFontColor: '#112233',
      startSime: 1700000000,
      endTime: 1700000010,
      message: '测试 👩‍💻',
      token: 'private',
      ts: 45,
      userInfo: UserInfo(
        face: 'http://i0.hdslb.com/avatar.png?sign=private',
        faceFrame: 'https://unrelated.invalid/image',
        uname: '作者',
        nameColor: '#000000',
      ),
      medalInfo: UinfoMedal(
        name: '勋章',
        level: 12,
        v2MedalColorStart: '#aabbcc88',
      ),
    );
    Map card() => iosSuperChat(item, width: 255, scale: 1.1, opacity: 0.75);
    final data = card();
    expect(data['id'], item.id);
    expect(data['avatar'], 'https://i0.hdslb.com/avatar.png');
    expect(data['message'], item.message);
    expect(data['top'], 0xffaabbcc);
    expect(data['badge'], 0x88aabbcc);
    expect(data['medal'], '勋章 12');
    expect(data['end'], item.endTime);
    expect(data['scale'], 1.1);
    expect(data['opacity'], 0.75);
    expect(data['width'], 255);
    expect(data.toString(), isNot(contains('private')));
    for (final key in ['uid', 'token', 'ts', 'bottom', 'frame', 'wallpaper']) {
      expect(data, isNot(contains(key)));
    }
    item.expired = true;
    expect(card()['end'], 0);
  });
}

import 'package:PiliPlus/common/widgets/flutter/text_field/controller.dart'
    show RichTextItem;
import 'package:PiliPlus/plugin/pl_player/ios_native/draft.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const style = {'mode': 1, 'color': 0xffff7204, 'size': 25};
  test('Video composer counts composed characters, not UTF-16 code units', () {
    final text = '👨‍👩‍👧‍👦' * 98 + 'é中';
    final draft = IosVideoDraft.read({...style, 'text': text}, vip: false);
    expect(draft?.text, text);
    expect(draft?.style, (
      mode: 1,
      fontSize: 25,
      color: const Color(0xffff7204),
    ));
    expect(
      IosVideoDraft.read({...style, 'text': '${text}x'}, vip: true),
      isNull,
    );
  });
  test(
    'Style changes preserve approved modes and recheck access to rainbow',
    () {
      for (final mode in [1, 4, 5]) {
        for (final size in [18, 25]) {
          final fields = {'mode': mode, 'size': size, 'color': 0, 'text': '测试'};
          expect(IosVideoDraft.read(fields, vip: true)?.style, (
            mode: mode,
            fontSize: size,
            color: const Color(0x00000000),
          ));
          expect(
            IosVideoDraft.read(fields, vip: false)?.style.color,
            const Color(0xffffffff),
          );
        }
      }
      for (final wrong in [
        {'mode': 3},
        {'size': 0},
        {'size': 26},
        {'color': -1},
        {'color': 0x7fffffff},
      ]) {
        expect(
          IosVideoDraft.read({...style, 'text': '测试', ...wrong}, vip: true),
          isNull,
        );
      }
    },
  );
  for (final outcome in ['cancel', 'retry', 'changed', 'throw']) {
    test('Video post failure requires a new confirmation ($outcome)', () async {
      var valid = true;
      var editors = 0;
      var submissions = 0;
      final drafts = <String>[];
      var errors = 0;
      final result = await IosVideoDraft.compose(
        active: () => valid,
        isVip: () => true,
        edit: () async {
          editors++;
          return {
            ...style,
            'text': '第$editors次',
            'action': editors == 1 || (outcome == 'retry' && editors == 2)
                ? 'send'
                : 'cancel',
          };
        },
        save: (draft) => drafts.add(draft.text),
        publish: (draft) async {
          submissions++;
          if (outcome == 'changed') valid = false;
          if (outcome == 'throw') throw StateError('offline');
          if (outcome == 'changed' || submissions > 1) return draft.text;
          return null;
        },
        onError: () => errors++,
      );
      expect(errors, outcome == 'throw' ? 1 : 0);
      expect(submissions, outcome == 'retry' ? 2 : 1);
      expect(editors, outcome == 'changed' ? 1 : 2);
      expect(drafts.length, editors);
      expect(result, outcome == 'retry' ? '第2次' : isNull);
    });
  }

  test('A typed mention cannot redirect the original live reply', () {
    final reply = RichTextItem.fromStart(
      '@小明 ',
      rawText: '55',
      type: .at,
      id: '39',
    );
    final emoji = RichTextItem.fromStart('￼', rawText: '[吃瓜]', type: .emoji);
    final items = [reply, emoji];
    final draft = IosLiveDraft(items);
    expect(draft.text, '[吃瓜]');
    expect(
      identical(draft.revise(draft.text, keepMention: true), items),
      isTrue,
    );
    final edited = draft.revise('@别人 [吃瓜]', keepMention: true)!;
    expect(edited.first.rawText, '55');
    expect(edited.first.id, '39');
    expect(edited.last.range.start, reply.text.length);
    expect(edited.last.rawText, '@别人 [吃瓜]');
    final plain = draft.revise('@小明 ', keepMention: false)!;
    expect(plain.single.isText, isTrue);
    expect(draft.revise('', keepMention: false), isNull);
  });
}

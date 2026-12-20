part of 'view.dart';

extension _IosSegments on _PLVideoPlayerState {
  void _iosSegments() {
    final detail = videoDetailController;
    final entries = detail.playbackSegments;
    if (entries.isEmpty) return;
    String format(int ms) => DurationUtils.formatDuration(ms / 1000);
    _sheet('片段信息', [
      for (final entry in entries)
        IosMenuItem(
          entry.segmentType.title,
          note:
              '${format(entry.segment.$1)} 至 ${format(entry.segment.$2)}  ${entry.skipType.label}',
          dot: detail.blockConfig.blockColor[entry.segmentType.index],
          tap: detail.isBlock ? () => _iosVote(entry) : null,
          buttons: [
            if (entry.segment.$2 != 0)
              IosMenuItem(
                entry.skipType == SkipType.showOnly ? '跳至此片段' : '跳过此片段',
                icon: entry.skipType == SkipType.showOnly
                    ? Icons.my_location
                    : MdiIcons.debugStepOver,
                tap: () => detail.onSkip(
                  entry,
                  isSkip: entry.skipType != SkipType.showOnly,
                ),
              ),
          ],
        ),
    ]);
  }

  void _iosVote(SegmentModel entry) {
    final detail = videoDetailController;
    Future<void> vote({int? type, SegmentType? category}) async {
      if (!_activeHud ||
          !detail.isBlock ||
          !detail.playbackSegments.contains(entry)) {
        return;
      }
      final verb = category == null ? '投票' : '类别更改';
      try {
        final response = await SponsorBlock.voteOnSponsorTime(
          uuid: entry.uuid,
          type: type,
          category: category,
        );
        SmartDialog.showToast('$verb${response.isSuccess ? '成功' : '失败'}');
      } catch (_) {
        SmartDialog.showToast('$verb失败');
      }
    }

    _sheet(entry.segmentType.title, [
      IosMenuItem('赞成票', tap: () => vote(type: 1)),
      IosMenuItem('反对票', tap: () => vote(type: 0)),
      IosMenuItem(
        '更改类别',
        detail: true,
        tap: () => _sheet('更改类别', [
          for (final kind in SegmentType.values)
            IosMenuItem(
              kind.title,
              dot: detail.blockConfig.blockColor[kind.index],
              tap: () => vote(category: kind),
            ),
        ]),
      ),
    ]);
  }

  Future<void> _iosEditSegments() async {
    if (_editingSegments || !_activeHud) return;
    final detail = videoDetailController;
    final player = plPlayerController;
    final cid = detail.cid.value;
    final draft = detail.postList;
    bool valid() =>
        _activeHud && detail.cid.value == cid && !player.isVerificationSession;
    double now() => player.positionInMilliseconds / 1000;
    double total() => player.durationInMilliseconds / 1000;
    void add() => draft.insert(0, PostSegmentModel.at(now()));
    if (draft.isEmpty) add();
    _editingSegments = true;
    try {
      while (valid()) {
        Future<void> Function()? next;
        bool done = false;

        IosMenuItem boundary(PostSegmentModel row, bool first) {
          final label = first ? '开始' : '结束';
          final value = DurationUtils.formatDuration(
            first ? row.segment.first : row.segment.second,
          );
          void edit() {
            next = () async {
              final response = await _form(
                label,
                fields: [
                  {'label': label, 'value': value},
                ],
              );
              if (!valid()) return;
              if (response?['fields'] case [final String text]) {
                final seconds = PostSegmentModel.parseTime(text, total());
                if (seconds == null) {
                  SmartDialog.showToast('时间超出视频范围');
                } else {
                  row.setTime(first, seconds);
                }
              }
            };
          }

          return IosMenuItem(
            '$label  $value',
            tap: edit,
            buttons: [
              IosMenuItem(
                '设为当前',
                icon: Icons.my_location,
                tap: () => row.setTime(first, now()),
              ),
              IosMenuItem(
                first ? '视频开头' : '视频结尾',
                icon: first ? Icons.first_page : Icons.last_page,
                tap: () => row.setTime(first, first ? 0 : total()),
              ),
              IosMenuItem('编辑', icon: Icons.edit, tap: edit),
            ],
          );
        }

        final acted = await _sheet('提交片段', [
          IosMenuItem('添加片段', icon: Icons.add, tap: add),
          for (final (i, row) in draft.indexed) ...[
            IosMenuItem(
              '片段 ${i + 1}',
              dot: detail.blockConfig.blockColor[row.category.index],
              buttons: [
                IosMenuItem(
                  '预览',
                  icon: Icons.preview_outlined,
                  tap: () => detail.previewSegment(row),
                ),
                IosMenuItem(
                  '移除',
                  icon: Icons.clear,
                  tap: () => draft.remove(row),
                ),
              ],
            ),
            if (row.actionType != ActionType.full) ...[
              boundary(row, true),
              if (row.category != SegmentType.poi_highlight)
                boundary(row, false),
            ],
            IosMenuItem(
              '分类',
              note: row.category.title,
              detail: true,
              tap: () {
                next = () async {
                  await _sheet('分类', [
                    for (final kind in SegmentType.values)
                      IosMenuItem(
                        kind.title,
                        selected: kind == row.category,
                        dot: detail.blockConfig.blockColor[kind.index],
                        tap: () => row.setCategory(kind),
                      ),
                  ]);
                };
              },
            ),
            IosMenuItem(
              '行为类别',
              note: row.actionType.title,
              detail: true,
              tap: () {
                next = () async {
                  await _sheet('行为类别', [
                    for (final action in ActionType.values)
                      IosMenuItem(
                        action.title,
                        selected: row.actionType == action,
                        enabled: row.category.toActionType.contains(action),
                        tap: () => row.setAction(action),
                      ),
                  ]);
                };
              },
            ),
          ],
          if (draft.isNotEmpty)
            IosMenuItem(
              '提交',
              icon: Icons.send,
              tap: () {
                next = () async {
                  final confirm = await _form('确定无误再提交', confirm: '确定提交');
                  if (confirm != null && valid()) {
                    done = await PostPanel.submit(detail, total());
                  }
                };
              },
            ),
        ], key: 'post-$cid');
        if (!acted || !valid()) break;
        await next?.call();
        if (done) break;
      }
    } finally {
      _editingSegments = false;
    }
  }
}

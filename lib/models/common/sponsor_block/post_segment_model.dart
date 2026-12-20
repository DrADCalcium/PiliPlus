import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';

class PostSegmentModel {
  PostSegmentModel({
    required this.segment,
    required this.category,
    required this.actionType,
  });
  Pair<double, double> segment;
  SegmentType category;
  ActionType actionType;

  factory PostSegmentModel.at(double seconds) => PostSegmentModel(
    segment: Pair(first: 0, second: seconds),
    category: SegmentType.sponsor,
    actionType: ActionType.skip,
  );

  void setTime(bool first, double seconds) {
    if (!seconds.isFinite || seconds < 0) return;
    if (actionType == ActionType.full) {
      segment.first = segment.second = 0;
    } else if (category == SegmentType.poi_highlight) {
      segment.first = segment.second = seconds;
    } else if (first) {
      segment.first = seconds;
    } else {
      segment.second = seconds;
    }
  }

  bool accepts(double duration) =>
      duration.isFinite &&
      duration > 0 &&
      segment.first.isFinite &&
      segment.second.isFinite &&
      segment.first >= 0 &&
      segment.second <= duration &&
      category.toActionType.contains(actionType) &&
      switch (actionType) {
        ActionType.full => segment.first == 0 && segment.second == 0,
        ActionType.poi => segment.first == segment.second,
        _ => segment.first < segment.second,
      };

  void setCategory(SegmentType value) {
    category = value;
    if (!value.toActionType.contains(actionType)) {
      actionType = value.toActionType.first;
    }
    setTime(true, segment.first);
  }

  void setAction(ActionType value) {
    if (!category.toActionType.contains(value)) return;
    actionType = value;
    setTime(true, segment.first);
  }

  static double? parseTime(String text, double duration) {
    final fields = text.trim().split(':');
    if (fields.length > 3 || !duration.isFinite) return null;
    var seconds = 0.0;
    for (final part in fields) {
      final value = double.tryParse(part.trim());
      if (value == null || !value.isFinite || value < 0) return null;
      seconds = seconds * 60 + value;
    }
    return seconds <= duration ? seconds : null;
  }
}

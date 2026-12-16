Duration iosOutputInspectionInterval({
  required bool adaptive,
  required bool healthy,
  required bool warmingUp,
  required bool dynamicDolby,
}) {
  if (!adaptive || warmingUp) return const Duration(milliseconds: 500);
  if (!healthy) return const Duration(milliseconds: 250);
  return Duration(seconds: dynamicDolby ? 1 : 2);
}

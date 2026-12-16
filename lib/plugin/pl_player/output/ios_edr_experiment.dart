/// Each test build changes at most one rendering option after attachment.
/// Unrecognized values leave the original quality configuration unchanged.
List<List<String>> iosEdrExperimentOptions(String name) => switch (name) {
  'scale-bilinear' => [
    ['scale', 'bilinear'],
  ],
  'dscale-bilinear' => [
    ['dscale', 'bilinear'],
  ],
  'correct-downscaling-no' => [
    ['correct-downscaling', 'no'],
  ],
  'sigmoid-upscaling-no' => [
    ['sigmoid-upscaling', 'no'],
  ],
  'video-sync-audio' => [
    ['video-sync', 'audio'],
  ],
  _ => const [],
};

const iosEdrExperimentName = String.fromEnvironment(
  'PILIPLUS_IOS_EDR_EXPERIMENT',
);

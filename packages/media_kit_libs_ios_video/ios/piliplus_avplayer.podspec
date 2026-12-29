Pod::Spec.new do |s|
  s.name = 'piliplus_avplayer'
  s.version = '1.1.4'
  s.summary = 'PiliPlus native AVPlayer playback and HLS transport.'
  s.homepage = 'https://github.com/DrADCalcium/PiliPlus'
  s.license = { :file => '../LICENSE' }
  s.author = 'PiliPlus contributors'
  s.source = { :path => '.' }
  s.source_files = [
    'Classes/PiliPlusAVPlayerPlugin.swift',
    'Classes/AV*.swift',
    'Classes/Player/Bridge/*.swift',
    'Classes/Player/Transport/*.swift',
    'Classes/Player/Engines/{PlaybackBuffer,PlayerTiming}.swift',
    'Classes/Player/Presentation/{VideoGeometry,VideoViewport+iOS,PlayerMotion}.swift'
  ]
  s.dependency 'Flutter'
  s.frameworks = 'AVFoundation', 'AVKit', 'CoreImage'
  s.platform = :ios, '15.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end

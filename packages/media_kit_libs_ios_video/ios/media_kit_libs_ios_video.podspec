require_relative 'prepare_frameworks'

Pod::Spec.new do |s|
  PiliPlusMpv.prepare
  s.name = 'media_kit_libs_ios_video'
  s.version = '1.1.4'
  s.summary = 'Shared libmpv and iOS HDR surface for PiliPlus.'
  s.homepage = 'https://github.com/DrADCalcium/PiliPlus'
  s.license = { :file => '../LICENSE' }
  s.author = 'PiliPlus contributors'
  s.source = { :path => '.' }
  s.source_files = 'Classes/**/*.swift'
  s.dependency 'Flutter'
  s.vendored_frameworks = 'Frameworks/*.xcframework'
  s.platform = :ios, '15.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end

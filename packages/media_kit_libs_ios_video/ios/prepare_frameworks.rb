require 'digest'
require 'fileutils'
require 'tmpdir'

module PiliPlusMpv
  VERSION = 'v0.7.3-mydia.5'
  SHA256 = '0ee882462929c88023a68a97896347fc37008a329e74a0c27b019baa5a9d4353'
  URL = "https://github.com/getmydia/libmpv-darwin-build/releases/download/#{VERSION}/libmpv-xcframeworks_#{VERSION}_ios-universal-video-hdr.tar.gz"
  SLICES = { 'ios' => 'ios-arm64', 'ios-simulator' => 'ios-arm64_x86_64-simulator' }.freeze

  def self.prepare
    root = File.realpath(__dir__)
    target = File.join(root, 'Frameworks')
    stamp = File.join(target, '.sha256')
    return if File.file?(stamp) && File.read(stamp) == SHA256 && valid?(target)

    Dir.mktmpdir('mpv-', root) do |tmp|
      archive = File.join(tmp, 'mpv.tar.gz')
      raise 'Failed to fetch iOS libmpv' unless system('curl', '-fsSL', '--retry', '3', '-o', archive, URL)
      raise 'iOS libmpv SHA-256 mismatch' unless Digest::SHA256.file(archive).hexdigest == SHA256

      staged = File.join(tmp, 'Frameworks')
      Dir.mkdir(staged)
      raise 'Failed to extract iOS libmpv' unless system('tar', '-xzf', archive, '--strip-components', '1', '-C', staged)

      # The locked video and native event loop pods link -framework Mpv here.
      links = File.join(staged, '.symlinks', 'mpv')
      FileUtils.mkdir_p(links)
      SLICES.each do |sdk, slice|
        File.symlink("../../Mpv.xcframework/#{slice}", File.join(links, sdk))
      end
      raise 'Incomplete iOS HDR frameworks' unless valid?(staged)
      File.write(File.join(staged, '.sha256'), SHA256)
      File.rename(target, File.join(tmp, 'previous')) if File.exist?(target)
      File.rename(staged, target)
    end
  end

  def self.valid?(dir)
    SLICES.all? do |sdk, slice|
      File.file?(File.join(dir, '.symlinks', 'mpv', sdk, 'Mpv.framework', 'Mpv')) &&
        %w[Placebo MoltenVK].all? do |name|
          File.file?(File.join(dir, "#{name}.xcframework", slice, "#{name}.framework", name))
        end
    end
  end
end

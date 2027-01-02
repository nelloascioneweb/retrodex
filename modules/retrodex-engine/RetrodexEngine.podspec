require 'json'
require 'fileutils'
require 'open-uri'
require 'net/http'

# iOS side of the Retrodex engine module: the mkxp-z engine (one static
# library built by .github/workflows/engine-ios.yml) plus the Swift/ObjC code
# that starts a game on top of the React Native app.
#
# The engine library is downloaded from the GitHub release named in
# engine/IOS_RELEASE when CocoaPods reads this file (like build.gradle does
# for Android). Set RETRODEX_IOS_ENGINE_DIR to use a local build instead.

module_dir = __dir__
repo_dir = File.expand_path('../..', module_dir)
# On GitHub Actions, a branch other than main uses its own build of the engine
# or emulators when it made one (engine-ios.yml / emulators-ios.yml publish it
# as <tag>--<branch>), and otherwise main's.
retrodex_branch_tag = lambda do |tag, asset|
  ref = ENV['GITHUB_REF'].to_s
  return tag unless ref.start_with?('refs/heads/') && ref != 'refs/heads/main'
  branch_tag = "#{tag}--#{ENV['GITHUB_REF_NAME'].to_s.gsub(/[^A-Za-z0-9._-]/, '-')}"
  url = URI("https://github.com/nelloascioneweb/retrodex/releases/download/#{branch_tag}/#{asset}")
  found = Net::HTTP.start(url.host, url.port, use_ssl: true) { |h| h.head(url.path).code.to_i < 400 }
  found ? branch_tag : tag
rescue StandardError
  tag
end

engine_tag = ENV['RETRODEX_IOS_ENGINE_TAG'] ||
  retrodex_branch_tag.call("engine-ios-#{File.read(File.join(repo_dir, 'engine', 'IOS_RELEASE')).strip}", 'engine-ios-sim.tar.gz')
engine_dir = File.join(module_dir, 'ios', 'Engine')
xcframework = File.join(engine_dir, 'RetrodexMkxpz.xcframework')
stamp = File.join(engine_dir, '.tag')

local = ENV['RETRODEX_IOS_ENGINE_DIR']
if local && !local.empty?
  # A folder with sim/ and/or device/ subfolders (engine-ios-*.tar.gz contents).
  FileUtils.rm_rf(engine_dir)
  FileUtils.mkdir_p(engine_dir)
  libs = %w[sim device].map { |p| File.join(local, p, 'libretrodex-engine.a') }.select { |f| File.file?(f) }
  system('xcodebuild', '-create-xcframework', *libs.flat_map { |l| ['-library', l] }, '-output', xcframework) or
    raise 'Retrodex: xcodebuild -create-xcframework failed'
  rb = Dir[File.join(local, '*', 'rbconfig.rb')].first
  FileUtils.cp(rb, File.join(engine_dir, 'rbconfig.rb')) if rb
  File.write(stamp, 'local')
elsif !(File.directory?(xcframework) && File.file?(stamp) && File.read(stamp) == engine_tag)
  FileUtils.rm_rf(engine_dir)
  FileUtils.mkdir_p(engine_dir)
  libs = []
  %w[sim device].each do |platform|
    url = "https://github.com/nelloascioneweb/retrodex/releases/download/#{engine_tag}/engine-ios-#{platform}.tar.gz"
    dest = File.join(engine_dir, platform)
    FileUtils.mkdir_p(dest)
    archive = File.join(engine_dir, "#{platform}.tar.gz")
    begin
      Pod::UI.puts "Retrodex: downloading the iOS engine (#{platform}) from #{url}"
      URI.open(url, 'rb') { |src| File.binwrite(archive, src.read) }
    rescue OpenURI::HTTPError => e
      Pod::UI.warn "Retrodex: #{platform} engine not available (#{e.message})"
      next
    end
    system('tar', '-xzf', archive, '-C', dest) or raise "Retrodex: cannot unpack #{archive}"
    FileUtils.rm_f(archive)
    libs << File.join(dest, 'libretrodex-engine.a')
    rb = Dir[File.join(dest, '**', 'rbconfig.rb')].first
    FileUtils.cp(rb, File.join(engine_dir, 'rbconfig.rb')) if rb && !File.file?(File.join(engine_dir, 'rbconfig.rb'))
  end
  raise "Retrodex: no iOS engine found in release #{engine_tag}" if libs.empty?
  system('xcodebuild', '-create-xcframework', *libs.flat_map { |l| ['-library', l] }, '-output', xcframework) or
    raise 'Retrodex: xcodebuild -create-xcframework failed'
  %w[sim device].each { |p| FileUtils.rm_f(File.join(engine_dir, p, 'libretrodex-engine.a')) }
  File.write(stamp, engine_tag)
end

# GBA / DS emulators (mGBA, melonDS DS) and rdxtools (xdelta, libarchive),
# built by .github/workflows/emulators-ios.yml: the release named in
# emulators/IOS_RELEASE. RETRODEX_IOS_EMU_DIR = a local folder instead.
emu_tag = ENV['RETRODEX_IOS_EMU_TAG'] ||
  retrodex_branch_tag.call(File.read(File.join(repo_dir, 'emulators', 'IOS_RELEASE')).strip, 'emu-ios.tar.gz')
emu_dir = File.join(module_dir, 'ios', 'Emu')
emu_stamp = File.join(emu_dir, '.tag')
emu_frameworks = %w[mgba_libretro melondsds_libretro rdxtools].map { |n| "ios/Emu/#{n}.xcframework" }
emu_local = ENV['RETRODEX_IOS_EMU_DIR']
if emu_local && !emu_local.empty?
  FileUtils.rm_rf(emu_dir)
  FileUtils.mkdir_p(emu_dir)
  FileUtils.cp_r(Dir[File.join(emu_local, '*.xcframework')], emu_dir)
  File.write(emu_stamp, 'local')
elsif !(File.file?(emu_stamp) && File.read(emu_stamp) == emu_tag &&
        emu_frameworks.all? { |f| File.directory?(File.join(module_dir, f)) })
  FileUtils.rm_rf(emu_dir)
  FileUtils.mkdir_p(emu_dir)
  url = "https://github.com/nelloascioneweb/retrodex/releases/download/#{emu_tag}/emu-ios.tar.gz"
  archive = File.join(emu_dir, 'emu-ios.tar.gz')
  Pod::UI.puts "Retrodex: downloading the iOS emulators from #{url}"
  URI.open(url, 'rb') { |src| File.binwrite(archive, src.read) }
  system('tar', '-xzf', archive, '-C', emu_dir) or raise "Retrodex: cannot unpack #{archive}"
  FileUtils.rm_f(archive)
  File.write(emu_stamp, emu_tag)
end

Pod::Spec.new do |s|
  s.name           = 'RetrodexEngine'
  s.version        = '0.1.0'
  s.summary        = 'mkxp-z engine for Retrodex (iOS)'
  s.description    = 'Runs RPG Maker XP/VX/VX Ace games with mkxp-z inside the Retrodex app.'
  s.license        = 'GPL-3.0-or-later'
  s.author         = 'Retrodex'
  s.homepage       = 'https://github.com/nelloascioneweb/retrodex'
  s.platforms      = { :ios => '16.4' }
  s.swift_version  = '5.9'
  s.source         = { git: 'https://github.com/nelloascioneweb/retrodex.git' }
  s.static_framework = true

  s.dependency 'ExpoModulesCore'
  s.dependency 'ZIPFoundation', '~> 0.9.19'

  s.source_files = 'ios/*.{h,c,m,mm,swift}'
  s.public_header_files = %w[ios/RetrodexGameLauncher.h ios/RetrodexEmulator.h ios/RetrodexRomPatch.h ios/RetrodexSubtitles.h]
  s.vendored_frameworks = ['ios/Engine/RetrodexMkxpz.xcframework'] + emu_frameworks
  s.resource_bundles = {
    'RetrodexEngineAssets' => [
      'android/src/main/assets/retrodex/win32_wrap.rb',
      'android/src/main/assets/subs/*',
      'ios/Engine/rbconfig.rb'
    ]
  }
  s.frameworks = %w[
    UIKit Foundation QuartzCore OpenGLES Metal CoreGraphics CoreMotion CoreHaptics
    GameController WebKit AVFoundation AudioToolbox CoreAudio CoreBluetooth CoreFoundation
    CFNetwork Security MetricKit PhotosUI UniformTypeIdentifiers
  ]
  s.libraries = %w[c++ z bz2 iconv]
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'SWIFT_COMPILATION_MODE' => 'wholemodule',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17'
  }
end

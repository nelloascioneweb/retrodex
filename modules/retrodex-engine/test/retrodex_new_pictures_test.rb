# Tests for the pictures a game makes while it is played, in the engine preload
# (modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb,
# section "retrodex-newpictures").
# Run: ruby modules/retrodex-engine/test/retrodex_new_pictures_test.rb
require "minitest/autorun"
require "tmpdir"
require "fileutils"

module System
  def self.puts(_) end
  # As the engine: only the files listed at the start can be opened.
  def self.reload_cache
    $reloads += 1
    $listed = Dir["Graphics/**/*.png"]
  end
end
class Bitmap
  attr_reader :data
  def initialize(name, height = nil)
    return if height
    file = [name, name + ".png"].find { |f| $listed.include?(f) } or raise Errno::ENOENT, name
    @data = File.binread(file)
  end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
src = File.read(PRELOAD)
SECTION = src[/^# >>> retrodex-newpictures.*?^# <<< retrodex-newpictures$/m] or raise "retrodex-newpictures section not found"
[src[/^# >>> retrodex-path.*?^# <<< retrodex-path$/m], SECTION].each { |s| eval(s, TOPLEVEL_BINDING, PRELOAD) }

class RetrodexNewPicturesTest < Minitest::Test
  def setup
    @old = Dir.pwd
    @dir = Dir.mktmpdir("retrodex-new-pictures")
    Dir.chdir(@dir)
    FileUtils.mkdir_p("Graphics/Icons")
    File.binwrite("Graphics/Icons/old.png", "old")
    start
  end

  def teardown
    Dir.chdir(@old)
    FileUtils.rm_rf(@dir)
  end

  # The game starts: the engine lists its files.
  def start
    $reloads = 0
    $listed = Dir["Graphics/**/*.png"]
    RetrodexNewPictures.instance_variable_set(:@known, nil)
    RetrodexNewPictures.prepare
  end

  def test_a_picture_made_while_playing
    assert_equal "old", Bitmap.new("Graphics/Icons/old").data
    File.binwrite("Graphics/Icons/new.png", "new")
    assert_equal "new", Bitmap.new("Graphics/Icons/new").data
    File.binwrite("Graphics/Icons/other.png", "other")
    assert_equal "other", Bitmap.new("Graphics/Icons/other.png").data
    assert_equal 1, $reloads
    start
    File.binwrite("Graphics/Icons/third.png", "third")
    assert_equal "third", Bitmap.new("Graphics/Icons/third").data
    assert_equal 0, $reloads
  end

  def test_a_picture_that_is_not_there
    assert_raises(Errno::ENOENT) { Bitmap.new("Graphics/Icons/none") }
    File.binwrite("Graphics/Icons/empty.png", "")
    assert_raises(Errno::ENOENT) { Bitmap.new("Graphics/Icons/empty") }
    assert_equal 0, $reloads
    assert_nil Bitmap.new(32, 32).data
  end

  # Opened again in the same process: wrapped once.
  def test_wrapped_once
    RetrodexNewPictures.wrap(Bitmap)
    assert_equal "old", Bitmap.new("Graphics/Icons/old").data
  end
end

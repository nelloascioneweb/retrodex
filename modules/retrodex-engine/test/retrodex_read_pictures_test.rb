# Tests for pictures whose points were read (win32_wrap.rb, section
# retrodex-read-pictures): their texture is given back when they are disposed.
# Run: ruby modules/retrodex-engine/test/retrodex_read_pictures_test.rb
require "minitest/autorun"

# As the engine does (Bitmap::releaseResources): with a copy of the points the
# texture is forgotten; any change throws the copy away.
class ReadBitmap
  class << self; attr_accessor :textures; end
  self.textures = 0
  attr_reader :clears
  def initialize(moving: false)
    ReadBitmap.textures += 1
    @clears = 0
    @moving = moving
  end
  def get_pixel(x, y)
    raise ArgumentError, "disposed" if @disposed
    @copy = true
    [x, y]
  end
  def fill_rect(x, y, w, h, color)
    raise "moving picture" if @moving
    raise ArgumentError, "disposed" if @disposed
    raise "the picture changes" unless [x, y, w, h] == [0, 0, 1, 1] && color == [0, 0]
    @clears += 1
    @copy = nil
  end
  def dispose
    return if @disposed
    ReadBitmap.textures -= 1 unless @copy
    @disposed = true
  end
  def disposed?; @disposed ? true : false; end
end

module ReadGraphics
  def self.update; @updates = @updates.to_i + 1; end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
SECTION = File.read(PRELOAD)[/^# >>> retrodex-read-pictures.*?^# <<< retrodex-read-pictures$/m] || raise("section not found")
eval(SECTION.gsub(/\bBitmap\b/, "ReadBitmap").gsub(/\bGraphics\b/, "ReadGraphics"), TOPLEVEL_BINDING, PRELOAD)

class RetrodexReadPicturesTest < Minitest::Test
  def setup
    ReadBitmap.textures = 0
    RetrodexReadPictures.read.clear
  end

  def test_a_read_picture_gives_its_texture_back
    b = ReadBitmap.new
    assert_equal [3, 4], b.get_pixel(3, 4)
    b.dispose
    assert b.disposed?
    assert_equal 0, ReadBitmap.textures
  end

  def test_a_picture_never_read_is_left_alone
    b = ReadBitmap.new
    b.dispose
    assert_equal 0, b.clears
    assert_equal 0, ReadBitmap.textures
  end

  def test_disposed_twice
    b = ReadBitmap.new
    b.get_pixel(0, 0)
    2.times { b.dispose }
    assert_equal 1, b.clears
    assert_equal 0, ReadBitmap.textures
  end

  def test_a_picture_that_cannot_be_cleared_is_disposed_all_the_same
    b = ReadBitmap.new(moving: true)
    b.get_pixel(0, 0)
    b.dispose
    assert b.disposed?
  end

  def test_a_picture_never_disposed_lets_go_when_nobody_reads_it
    b = ReadBitmap.new
    b.get_pixel(0, 0)
    60.times { ReadGraphics.update }
    assert_equal 0, b.clears
    60.times { ReadGraphics.update }
    assert_equal 1, b.clears
    assert_empty RetrodexReadPictures.read
    b.dispose
    assert_equal 1, b.clears
    assert_equal 0, ReadBitmap.textures
  end

  def test_a_picture_read_all_the_time_keeps_its_copy
    b = ReadBitmap.new
    600.times { |i| b.get_pixel(0, 0) if i % 20 == 0; ReadGraphics.update }
    assert_equal 0, b.clears
    assert_equal 1, RetrodexReadPictures.read.size
    b.dispose
    130.times { ReadGraphics.update }
    assert_empty RetrodexReadPictures.read
  end

  def test_a_game_that_wraps_them_and_a_restart
    ReadBitmap.class_eval { alias_method :game_dispose, :dispose; def dispose; game_dispose; end }
    ReadBitmap.class_eval { alias_method :game_pixel, :get_pixel; def get_pixel(x, y); game_pixel(x, y); end }
    ReadGraphics.singleton_class.class_eval { alias_method :game_update, :update; def update; game_update; end }
    RetrodexReadPictures.run
    b = ReadBitmap.new
    assert_equal [1, 2], b.get_pixel(1, 2)
    ReadGraphics.update
    b.dispose
    assert_equal 0, ReadBitmap.textures
  end

  def test_a_game_with_its_own_fill_rect
    ReadBitmap.class_eval { def fill_rect(*); raise NoMethodError, "the game's own"; end }
    b = ReadBitmap.new
    b.get_pixel(0, 0)
    b.dispose
    assert_equal 0, ReadBitmap.textures
  end
end

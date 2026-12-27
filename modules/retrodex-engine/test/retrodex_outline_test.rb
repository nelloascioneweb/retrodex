# Tests for the outline of Pokemon Xenoverse's chosen Pokemon (win32_wrap.rb,
# section retrodex-outline): the points changed together, same picture.
# Run: ruby modules/retrodex-engine/test/retrodex_outline_test.rb
require "minitest/autorun"

# The engine's own bitmap is not used: this one counts how it is read.
class OutlineBitmap
  Point = Struct.new(:red, :green, :blue, :alpha)
  attr_reader :width, :height, :reads, :writes
  attr_accessor :hires
  def initialize(width, height, points); @width, @height, @points, @reads, @writes = width, height, points, 0, 0; end
  def raw_data; @reads += 1; @points.flatten.pack("C*"); end
  def raw_data=(raw); @writes += 1; @points = raw.unpack("C*").each_slice(4).to_a; end
  def get_pixel(x, y); @reads += 1; Point.new(*@points[y * width + x].map(&:to_f)); end
  def set_pixel(x, y, c); @points[y * width + x] = [c.red, c.green, c.blue, c.alpha].map(&:to_i); end
  def points; @points; end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-outline.*?^# <<< retrodex-outline$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)

# A class with the lines the correction looks for, written for this test.
OUTLINE_GAME = <<~'RUBY'
  class OutlineSprite
    attr_accessor :bitmap
    def initialize(bitmap); @bitmap = bitmap; end
    def add_outline(c1)
      bmp = self.bitmap
      for y in 0...bmp.height
        for x in 0...bmp.width
          pixel = self.bitmap.get_pixel(x,y)
          if pixel.alpha>0 && pixel.alpha <255
            self.bitmap.set_pixel(x,y,c1)
          end
        end
      end
      :done
    end
  end
RUBY

class RetrodexOutlineTest < Minitest::Test
  WHITE = OutlineBitmap::Point.new(248.0, 248.0, 248.0, 255.0)

  def picture(seed = 7)
    random = Random.new(seed)
    points = Array.new(12 * 9) { [random.rand(256), random.rand(256), random.rand(256), [0, 1, 80, 254, 255].sample(random: random)] }
    OutlineBitmap.new(12, 9, points)
  end

  def outlined(source, bitmap, color = WHITE)
    space = Module.new
    space.module_eval(source)
    assert_equal :done, space.const_get(:OutlineSprite).new(bitmap).add_outline(color)
    bitmap
  end

  def test_same_picture_with_one_reading
    [WHITE, OutlineBitmap::Point.new(10.0, 200.0, 30.0, 128.0)].each do |color|
      before = outlined(OUTLINE_GAME, picture, color)
      after = outlined(RetrodexOutline.fix(OUTLINE_GAME), picture, color)
      assert_equal before.points, after.points
      assert_equal [108, 1, 1], [before.reads, after.reads, after.writes]
    end
  end

  def test_windows_line_ends
    fixed = RetrodexOutline.fix(OUTLINE_GAME.gsub("\n", "\r\n"))
    assert_equal RetrodexOutline.fix(OUTLINE_GAME), fixed.delete("\r")
  end

  def test_nothing_to_change_nothing_given_back
    bitmap = OutlineBitmap.new(2, 1, [[1, 2, 3, 0], [4, 5, 6, 255]])
    RetrodexOutline.solid(bitmap, WHITE)
    assert_equal [[[1, 2, 3, 0], [4, 5, 6, 255]], 0], [bitmap.points, bitmap.writes]
  end

  def test_large_twin_goes_one_by_one
    bitmap = picture
    bitmap.hires = Object.new
    RetrodexOutline.solid(bitmap, WHITE)
    assert_equal [outlined(OUTLINE_GAME, picture).points, 0], [bitmap.points, bitmap.writes]
  end

  def test_other_scripts_left_alone
    assert_nil RetrodexOutline.fix("for y in 0...bmp.height\nend\n")
    assert_nil RetrodexOutline.fix(RetrodexOutline.fix(OUTLINE_GAME))
    assert_nil RetrodexOutline.fix(nil)
  end
end

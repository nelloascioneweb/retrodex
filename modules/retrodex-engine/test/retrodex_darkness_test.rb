# Tests for the dark of the caves (win32_wrap.rb, section retrodex-darkness).
# Run: ruby modules/retrodex-engine/test/retrodex_darkness_test.rb
require "minitest/autorun"

module System
  def self.puts(*); end
end
Color = Struct.new(:red, :green, :blue, :alpha)
Rect = Struct.new(:x, :y, :width, :height)
class Sprite
  attr_accessor :bitmap
  def initialize(*); end
end
# Keeps its pixels, and counts what is painted.
class Bitmap
  W, H = 120, 80
  attr_reader :pixels, :count
  def initialize(*); @pixels = Array.new(W * H); @count = 0; end
  def clear; @count += 1; @pixels.fill(nil); end
  def disposed?; false; end
  def fill_rect(*a)
    @count += 1
    c = a.pop
    x, y, w, h = a.size == 1 ? a[0].to_a : a.map(&:to_i)
    ([y, 0].max...[y + h, H].min).each { |j| ([x, 0].max...[x + w, W].min).each { |i| @pixels[j * W + i] = c.to_a } }
  end
  def blt(x, _y, *) ; @count += 1; @pixels[x] = :picture; end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-darkness.*?^# <<< retrodex-darkness$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)

# A sprite that paints lights in columns as the games do, written for this test.
DARK = <<~'RUBY'
  class DarknessSprite < Sprite
    attr_accessor :lights, :picture, :early, :fail
    attr_reader :darkness
    def initialize
      super()
      @darkness = Bitmap.new(120, 80)
      self.bitmap = @darkness
      @lights = [[60, 40, 30]]
      refresh
    end

    def refresh
      return if @early
      @darkness.clear
      @darkness.fill_rect(Rect.new(0, 0, 120, 80), Color.new(0, 0, 0, 230))
      @darkness.blt(3, 0) if @picture
      3.times do |i|
        @lights.each do |x, y, r|
          r = (r * 0.9**i).floor
          (x - r..x + r).step(2) do |j|
            h = Math.sqrt(r * r - (j - x)**2).to_i
            @darkness.fill_rect(j, y - h, 2, h * 2, Color.new(0, 0, 0, 230.0 * (2 - i) / 3))
          end
        end
        raise "stop" if @fail
      end
    end
  end
RUBY

class RetrodexDarknessTest < Minitest::Test
  def dark(fixed, again = "")
    Object.send(:remove_const, :DarknessSprite) if Object.const_defined?(:DarknessSprite)
    [DARK, again].each { |s| Object.class_eval(fixed ? RetrodexDarkness.fix(s) || s : s) }
    DarknessSprite.new
  end

  def test_same_picture_with_less_painting
    walk = [[[60, 40, 30]], [[60, 40, 30], [10, 20, 25]], [[60, 40, 30], [8, 20, 25]], [[60, 40, 30], [-6, 90, 25]], [[0, 0, 3]], [[60, 40, 0]]]
    old, new = [false, true].map do |fixed|
      d = dark(fixed)
      [walk.map { |l| d.lights = l; d.refresh; d.bitmap.pixels.dup }, d.bitmap.count]
    end
    assert_equal old[0], new[0]
    assert_operator new[1], :<, old[1] * 0.75
  end

  def test_nothing_is_painted_when_nothing_changes
    d = dark(true)
    before = d.bitmap.count
    5.times { d.refresh }
    assert_equal before, d.bitmap.count
    assert_kind_of Bitmap, d.darkness
    d.early = true
    d.refresh
    assert_equal before, d.bitmap.count
  end

  # What a picture shows can change: with one, all is painted as before.
  def test_with_a_picture
    old, new = [false, true].map do |fixed|
      d = dark(fixed)
      d.picture = true
      3.times { d.refresh }
      d.picture = false
      d.refresh
      d.bitmap.pixels
    end
    assert_equal old, new
    d = dark(true)
    d.picture = true
    d.refresh
    before = d.bitmap.count
    d.refresh
    assert_operator d.bitmap.count, :>, before
  end

  # A script further on may wrap the method.
  def test_method_wrapped_by_a_later_script
    d = dark(true, "class DarknessSprite; alias old_refresh refresh; def refresh; old_refresh; @darkness.fill_rect(0, 0, 1, 1, Color.new(9, 9, 9, 9)); end; end")
    assert_equal [9, 9, 9, 9], d.bitmap.pixels[0]
    before = d.bitmap.count
    d.refresh
    assert_equal before, d.bitmap.count
  end

  def test_an_error_goes_to_the_game_and_the_bitmap_comes_back
    d = dark(true)
    d.fail = true
    assert_raises(RuntimeError) { d.refresh }
    assert_kind_of Bitmap, d.darkness
    d.fail = false
    d.refresh
    assert_equal dark(false).bitmap.pixels, d.bitmap.pixels
  end

  def test_only_where_it_belongs
    assert_nil RetrodexDarkness.fix("class DarknessSprite; end")
    assert_nil RetrodexDarkness.fix("@darkness.fill_rect(1)")
    fixed = RetrodexDarkness.fix(DARK)
    assert_equal DARK.lines.size, fixed.lines.size
    assert_nil RetrodexDarkness.fix(fixed)
  end
end

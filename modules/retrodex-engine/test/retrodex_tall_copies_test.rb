# Tests for the retrodex-tall-copies section of the engine preload
# (modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb):
# copies taller than the engine can make on chips with a limit of 16383.
# Run: ruby modules/retrodex-engine/test/retrodex_tall_copies_test.rb
require "minitest/autorun"

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-tall-copies.*?^# <<< retrodex-tall-copies$/m] || raise("retrodex-tall-copies not found"))

module System
  def self.puts(_msg); end
end
Rect = Struct.new(:x, :y, :width, :height)

class RetrodexTallCopiesTest < Minitest::Test
  # The engine: a copy goes through a picture rounded up to a power of two.
  def bitmap(max)
    Class.new do
      define_singleton_method(:max_size) { max }
      attr_reader :rows, :copies
      def initialize
        @rows = {}
        @copies = []
      end

      define_method(:blt) do |x, y, _source, rect, opacity = 255|
        copies << [x, y, rect.to_a, opacity]
        return self if [rect.width, rect.height].any? { |n| 2**Math.log2(n).ceil > max }
        rect.height.times { |i| rows[[x, y + i]] = rect.y + i }
        self
      end
    end
  end

  def test_fire_ash_outdoors_on_a_limit_of_16383
    klass = bitmap(16383)
    source = klass.new
    # The way of the game's TileWrap: 256x20032 in columns of 15360.
    draw = lambda do
      klass.new.tap do |b|
        b.blt(0, 0, source, Rect.new(0, 0, 256, 15360))
        b.blt(256, 0, source, Rect.new(0, 15360, 256, 4672))
      end
    end
    assert_empty draw.call.rows.select { |(x, _), _| x == 0 }, "the first column is lost without the fix"
    RetrodexTallCopies.install(klass)
    rows = draw.call.rows
    assert_equal 20032, rows.size
    assert(rows.all? { |(x, y), from| from == (x == 0 ? y : 15360 + y) })
  end

  def test_parts_cover_the_copy_once_with_its_opacity
    klass = bitmap(5000)
    RetrodexTallCopies.install(klass)
    b = klass.new
    assert_same b, b.blt(10, 20, klass.new, Rect.new(1, 2, 4097, 4100), 128)
    assert_equal [[10, 20, [1, 2, 4096, 4096], 128], [4106, 20, [4097, 2, 1, 4096], 128],
                  [10, 4116, [1, 4098, 4096, 4], 128], [4106, 4116, [4097, 4098, 1, 4], 128]], b.copies
  end

  def test_other_copies_are_the_engines
    klass = bitmap(16383)
    RetrodexTallCopies.install(klass)
    b = klass.new
    b.blt(3, 4, klass.new, Rect.new(0, 0, 32, 8192))
    b.blt(0, 0, b, Rect.new(0, 0, 32, 9000)) # onto itself: in parts it could read what it has just written
    assert_equal 2, b.copies.size
  end

  def test_nothing_changes_where_the_limit_is_a_power_of_two
    [4096, 8192, 16384, 32768].each do |max|
      klass = bitmap(max)
      RetrodexTallCopies.install(klass)
      refute klass.method_defined?(:retrodex_blt), max.to_s
    end
  end

  # Some games change Bitmap#blt their own way too.
  def test_a_game_with_its_own_change_and_a_second_install
    klass = bitmap(16383)
    RetrodexTallCopies.install(klass)
    RetrodexTallCopies.install(klass)
    klass.class_eval do
      alias_method :game_blt, :blt
      def blt(*args) = game_blt(*args)
    end
    b = klass.new
    b.blt(0, 0, klass.new, Rect.new(0, 0, 32, 15360))
    assert_equal 15360, b.rows.size
  end

  def test_the_preload_installs_it
    assert_match(/^RetrodexTallCopies\.install$/, File.read(PRELOAD))
  end
end

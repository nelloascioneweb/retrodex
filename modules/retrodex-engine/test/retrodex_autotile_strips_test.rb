# Tests for Essentials 20 and 21's animated tiles (win32_wrap.rb, section
# retrodex-autotile-strips), on pictures made of numbers.
# Run: ruby modules/retrodex-engine/test/retrodex_autotile_strips_test.rb
require "minitest/autorun"

Rect = Struct.new(:x, :y, :width, :height) unless defined?(Rect) && Rect.instance_methods.include?(:to_a)
module System; def self.puts(*); end; end
class Bitmap
  class << self
    attr_accessor :blts, :over, :alive
    def max_size; 16384; end
  end
  self.blts = self.over = self.alive = 0
  attr_reader :width, :height, :cells
  def initialize(width, height)
    @width, @height = width, height
    @cells = {} # one for each 8x8 square: enough, all is laid out by halves of 16
    Bitmap.alive += 1
  end
  def dispose; Bitmap.alive -= 1; end
  def blt(x, y, from, rect)
    Bitmap.blts += 1
    (0...rect.height).step(8) do |j|
      (0...rect.width).step(8) do |i|
        v = from.cells[[rect.x + i, rect.y + j]] or next
        next if x + i >= @width || y + j >= @height
        Bitmap.over += 1 if @cells[[x + i, y + j]]
        @cells[[x + i, y + j]] = v
      end
    end
  end
end
class TilemapRenderer
  SOURCE_TILE_WIDTH = SOURCE_TILE_HEIGHT = 32
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-autotile-strips.*?^# <<< retrodex-autotile-strips$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)

# RPG Maker XP's 48 shapes, by which sides and corners have a neighbour: worked
# out here, not taken from a game. Quarters are numbered from 1, 6 in a row.
module TileDrawingHelper
  def self.shape(corners: [], left: false, up: false, right: false, down: false)
    # each quarter: [plain, corner of its own, side across, side up or down, both]
    [[27, 5, left, up, 0], [28, 6, right, up, 1], [33, 11, left, down, 2], [34, 12, right, down, 3]].map do |plain, corner, across, along, i|
      col, row = i % 2, i / 2
      next corner if corners.include?(i) && !across && !along
      next plain unless across || along
      c = across ? (col == 0 ? 0 : 5) : 2 + col
      r = along ? (row == 0 ? 2 : 7) : 4 + row
      r * 6 + c + 1
    end
  end
  sets = (0..15).map { |n| { corners: (0..3).select { |i| n[i] == 1 } } }
  sides = [{ left: true }, { up: true }, { right: true }, { down: true }]
  free = [[1, 3], [2, 3], [0, 2], [0, 1]]
  sides.each_with_index { |s, i| 4.times { |n| sets << s.merge(corners: free[i].each_with_index.select { |_, k| n[k] == 1 }.map(&:first)) } }
  sets << { left: true, right: true } << { up: true, down: true }
  [[{ left: true, up: true }, 3], [{ up: true, right: true }, 2], [{ right: true, down: true }, 0], [{ left: true, down: true }, 1]].each { |s, c| sets << s << s.merge(corners: [c]) }
  sets << { left: true, up: true, right: true } << { left: true, up: true, down: true } << { left: true, right: true, down: true } << { up: true, right: true, down: true }
  sets << { left: true, up: true, right: true, down: true } << {}
  AUTOTILE_PATTERNS = sets.map { |s| shape(**s) }.each_slice(8).to_a
end

class RetrodexAutotileStripsTest < Minitest::Test
  def sheet(frames, height = 128)
    b = Bitmap.new(frames * 96, height)
    (0...b.width).step(8) { |x| (0...height).step(8) { |y| b.cells[[x, y]] = [x, y] } }
    b
  end

  # A quarter at a time, the slow way.
  def by_quarters(from)
    frames = from.width / 96
    out = Bitmap.new(frames * 32, 48 * 32)
    TileDrawingHelper::AUTOTILE_PATTERNS.flatten(1).each_with_index do |quarters, id|
      frames.times do |f|
        if from.height == 192 && [1, 2, 4, 8].include?(id)
          out.blt(f * 32, id * 32, from, Rect.new(f * 96 + ([1, 8].include?(id) ? 0 : 32), id < 4 ? 128 : 160, 32, 32))
        else
          quarters.each_with_index { |q, i| out.blt(f * 32 + i % 2 * 16, id * 32 + i / 2 * 16, from, Rect.new(f * 96 + (q - 1) % 6 * 16, (q - 1) / 6 * 16, 16, 16)) }
        end
      end
    end
    out
  end

  def test_there_are_48_shapes
    assert_equal 48, TileDrawingHelper::AUTOTILE_PATTERNS.flatten(1).uniq.size + 1 # the last one is a spare
  end

  def test_the_same_picture_with_fewer_copies
    [1, 2, 4, 8, 20].each do |frames|
      [128, 192].each do |height|
        from = sheet(frames, height)
        wanted = by_quarters(from)
        Bitmap.blts = Bitmap.over = 0
        got = RetrodexAutotileStrips.expand(from)
        assert_equal [wanted.width, wanted.height], [got.width, got.height]
        assert wanted.cells == got.cells, "#{frames} frames, #{height} high"
        assert_operator Bitmap.blts, :<, 48 * 4 * frames
        assert_equal 0, Bitmap.over, "nothing is drawn over something else: those are the slow copies"
      end
    end
  end

  def test_the_strip_is_freed
    from = sheet(4)
    n = Bitmap.alive
    RetrodexAutotileStrips.expand(from)
    assert_equal n + 1, Bitmap.alive
  end

  def test_too_wide_is_left_to_the_game
    assert_nil RetrodexAutotileStrips.expand(sheet(129))
  end

  def test_an_error_leaves_it_to_the_game
    from = sheet(1)
    n = Bitmap.alive
    def from.cells; raise "gone"; end
    assert_nil RetrodexAutotileStrips.expand(from)
    assert_equal n, Bitmap.alive
  end

  SCRIPT = <<~'RUBY'
    class TilemapRenderer
      module AutotileExpander
        def expand(bitmap)
          return bitmap if bitmap.height == SOURCE_TILE_HEIGHT
          expanded_format = (bitmap.height == SOURCE_TILE_HEIGHT * 6)
            pattern = TileDrawingHelper::AUTOTILE_PATTERNS[id >> 3][id % TILESET_TILES_PER_ROW]
                new_bitmap.blt(dest_x, dest_y, bitmap, rect)
        end
      end
    end
  RUBY
  def test_only_the_known_script_is_changed
    fixed = RetrodexAutotileStrips.fix(SCRIPT)
    assert_includes fixed, "RetrodexAutotileStrips.expand(bitmap)"
    assert_equal fixed.gsub("\n", "\r\n"), RetrodexAutotileStrips.fix(SCRIPT.gsub("\n", "\r\n"))
    assert_nil RetrodexAutotileStrips.fix(fixed)
    assert_nil RetrodexAutotileStrips.fix(SCRIPT.sub("id >> 3", "id / 8"))
    assert_nil RetrodexAutotileStrips.fix(nil)
  end
end

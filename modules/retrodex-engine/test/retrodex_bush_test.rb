# Tests for two Essentials 21 corrections (win32_wrap.rb): retrodex-bush, characters
# in tall grass, and retrodex-empty-tiles, the tiles past the edge of the map.
# Run: ruby modules/retrodex-engine/test/retrodex_bush_test.rb
require "minitest/autorun"

module Graphics
  class << self
    attr_accessor :frame_count
  end
  self.frame_count = 100
end
class Rect
  def initialize(*); end
end
class Bitmap
  class << self
    attr_accessor :made
  end
  self.made = 0
  def initialize(*); Bitmap.made += 1; @gone = false; end
  def dispose; @gone = true; end
  def disposed?; @gone; end
  def animated?; false; end
  def clear; end
  def blt(*); end
end
class Sprite
  attr_reader :sets
  %i[bitmap src_rect zoom_x visible].each do |m|
    attr_reader m
    define_method("#{m}=") { |v| @sets = (@sets || 0) + 1; instance_variable_set("@#{m}", v) }
  end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
%w[retrodex-bush retrodex-empty-tiles].each do |name|
  eval(File.read(PRELOAD)[/^# >>> #{name}.*?^# <<< #{name}$/m] || raise("section #{name} not found"), TOPLEVEL_BINDING, PRELOAD)
end

# What the game keeps a character's sheet in.
Sheet = Struct.new(:bitmap, :length) do
  def currentIndex; 0; end
end

# Classes with the lines the corrections look for, written for this test.
BUSH = <<~'RUBY'
  class BushBitmap
    attr_reader :bitmaps
    def initialize(bitmap, is_tile, depth)
      @bitmaps = []
      @bitmap = bitmap
      @isTile = is_tile
      @isBitmap = @bitmap.is_a?(Bitmap)
      @depth = depth
    end

    def bitmap
      thisBitmap = (@isBitmap) ? @bitmap : @bitmap.bitmap
      current = (@isBitmap) ? 0 : @bitmap.currentIndex
      unless @bitmaps[current]
        @bitmaps[current] = pbBushDepthBitmap(thisBitmap, @depth)
      end
      @bitmaps[current]
    end

    def pbBushDepthBitmap(bitmap, depth)
      Bitmap.new(bitmap, depth)
    end

    def dispose
      @bitmaps.each { |b| b&.dispose }
    end
  end
RUBY
TILES = <<~'RUBY'
  class TilemapRenderer
    class TileSprite < Sprite
      attr_accessor :shows_reflection, :bridge, :need_refresh
      def set_bitmap(filename, tile_id, autotile, animated, priority, bitmap)
        self.bitmap = bitmap
        self.src_rect = Rect.new(0, 0, 32, 32)
        self.zoom_x = 1
        @filename = filename
        @tile_id = tile_id
        @is_autotile = autotile
        @animated = animated
        @priority = priority
        @shows_reflection = false
        @bridge = false
        self.visible = !bitmap.nil?
        @need_refresh     = true
      end
    end

    def clear(tile)
            tile.set_bitmap("", 0, false, false, 0, nil)
    end
  end
RUBY
eval(RetrodexBush.fix(BUSH), TOPLEVEL_BINDING)
eval(RetrodexEmptyTiles.fix(TILES), TOPLEVEL_BINDING)

class RetrodexBushTest < Minitest::Test
  def setup
    RetrodexBush.kept.clear
    Graphics.frame_count = 100
    Bitmap.made = 0
    @sheet = Bitmap.new
  end

  def step_in(sheet = @sheet, depth = 12, tile = false)
    BushBitmap.new(Sheet.new(sheet, 1), tile, depth)
  end

  def test_the_second_step_uses_the_same_copy
    a = step_in; first = a.bitmap; a.dispose
    refute first.disposed?
    assert_same first, step_in.bitmap
    assert_equal 2, Bitmap.made # the sheet and one copy
  end

  def test_another_depth_or_sheet_has_its_own_copy
    one = step_in.bitmap
    refute_same one, step_in(@sheet, 24).bitmap
    refute_same one, step_in(Bitmap.new).bitmap
  end

  def test_a_sheet_drawn_on_is_copied_again
    a = step_in; old = a.bitmap; a.dispose
    @sheet.blt(0, 0, nil, nil)
    Graphics.frame_count += 5
    refute_same old, step_in.bitmap
    assert old.disposed?
  end

  def test_a_copy_drawn_on_is_not_used_again
    a = step_in; old = a.bitmap
    old.clear
    refute_same old, step_in.bitmap
    refute old.disposed?, "still shown"
  end

  def test_a_sheet_freed_frees_its_copy_when_nobody_shows_it
    a = step_in; old = a.bitmap
    @sheet.dispose
    Graphics.frame_count += 5
    RetrodexBush.drop_dead
    refute old.disposed?
    a.dispose
    Graphics.frame_count += 5
    RetrodexBush.drop_dead
    assert old.disposed?
  end

  def test_tiles_are_left_to_the_game
    a = step_in(@sheet, 12, true); copy = a.bitmap; a.dispose
    assert copy.disposed?
    assert_empty RetrodexBush.kept
  end

  def test_a_sheet_with_several_pictures_is_left_to_the_game
    a = BushBitmap.new(Sheet.new(@sheet, 2), false, 12); copy = a.bitmap; a.dispose
    assert copy.disposed?
    assert_empty RetrodexBush.kept
  end

  def test_the_older_wordings_are_found_too
    old = BUSH.sub("@bitmaps[current] = pbBushDepthBitmap(thisBitmap, @depth)", "@bitmaps[current]=Sprite_Character.pbBushDepthBitmap(thisBitmap,@depth)")
              .sub("(@isBitmap) ? 0 : @bitmap.currentIndex", "@isBitmap ? 0 : @bitmap.currentIndex")
              .sub("@bitmaps.each { |b| b&.dispose }", "for b in @bitmaps\n      b.dispose if b\n    end")
    [old, old.sub("thisBitmap,@depth", "thisBitmap,12"), old.gsub("\n", "\r\n")].each { |src| assert_includes RetrodexBush.fix(src), "prepend RetrodexBush" }
  end

  def test_no_more_than_the_limit_and_none_shown_is_freed
    shown = step_in; copy = shown.bitmap
    (RetrodexBush::MOST * 2).times do
      a = step_in(Bitmap.new); a.bitmap; a.dispose
      Graphics.frame_count += 3
    end
    assert_operator RetrodexBush.kept.size, :<=, RetrodexBush::MOST
    refute copy.disposed?
  end

  def test_when_all_are_shown_the_game_frees_its_own
    all = Array.new(RetrodexBush::MOST) { b = step_in(Bitmap.new); b.bitmap; b }
    extra = step_in; copy = extra.bitmap; extra.dispose
    assert copy.disposed?
    assert_equal RetrodexBush::MOST, RetrodexBush.kept.size
    refute all.any? { |b| b.bitmap.disposed? }
  end

  def test_other_scripts_are_left_alone
    assert_nil RetrodexBush.fix("class BushBitmap\nend\n")
    assert_nil RetrodexBush.fix(RetrodexBush.fix(BUSH))
    assert_nil RetrodexBush.fix(nil)
  end
end

class RetrodexEmptyTilesTest < Minitest::Test
  def setup
    @tile = TilemapRenderer::TileSprite.new
    empty
  end

  def empty; @tile.set_bitmap("", 0, false, false, 0, nil); end

  def test_an_empty_tile_is_left_alone
    n = @tile.sets
    3.times { empty }
    assert_equal n, @tile.sets
  end

  def test_a_tile_used_again_is_emptied_again
    @tile.set_bitmap("Outside", 400, false, false, 1, Bitmap.new)
    assert @tile.visible
    empty
    refute @tile.visible
    assert_nil @tile.bitmap
  end

  def test_a_tile_touched_since_is_emptied_again
    { :shows_reflection= => true, :bridge= => true, :need_refresh= => false, :visible= => true, :bitmap= => Bitmap.new }.each do |set, value|
      @tile.send(set, value)
      n = @tile.sets
      empty
      assert_operator @tile.sets, :>, n, set.to_s
    end
  end

  def test_other_scripts_are_left_alone
    assert_nil RetrodexEmptyTiles.fix("class TilemapRenderer\nend\n")
    assert_nil RetrodexEmptyTiles.fix(RetrodexEmptyTiles.fix(TILES))
    assert_equal RetrodexEmptyTiles.fix(TILES).gsub("\n", "\r\n"), RetrodexEmptyTiles.fix(TILES.gsub("\n", "\r\n"))
    assert_nil RetrodexEmptyTiles.fix(nil)
  end
end

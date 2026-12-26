# Tests for the Pokemon of the Elite Battle scripts (win32_wrap.rb, section
# retrodex-battle-pictures): one copy for each step of the animation.
# Run: ruby modules/retrodex-engine/test/retrodex_battle_pictures_test.rb
require "minitest/autorun"

class Rect
  attr_reader :x, :y, :width, :height
  def initialize(*a); set(*a); end
  def set(x, y, width, height); @x, @y, @width, @height = x, y, width, height; end
  def to_a; [x, y, width, height]; end
end
# A bitmap that remembers what was drawn on it.
class Bitmap
  class << self
    attr_accessor :clones, :draws
  end
  attr_reader :width, :height, :shows
  def initialize(width, height); @width, @height, @shows, @gone = width, height, [], false; end
  def initialize_copy(from); Bitmap.clones += 1; @shows = from.shows.dup; end
  def dispose; @gone = true; end
  def disposed?; @gone; end
  def animated?; false; end
  def clear; raise "disposed" if @gone; @shows = []; end
  def blt(x, y, from, rect); draw([x, y, from.shows.dup, rect.to_a]); end
  def stretch_blt(to, from, rect); draw([to.to_a, from.shows.dup, rect.to_a]); end
  def fill_rect(*a); draw(a); end
  def hue_change(hue); draw([:hue, hue]); end
  def draw(what); Bitmap.draws += 1; @shows += [what]; end
end
class Sprite
  attr_reader :bitmap, :src_rect
  def initialize; @src_rect = Rect.new(0, 0, 0, 0); end
  # As the engine: nothing happens with the bitmap it already has.
  def bitmap=(bitmap)
    return if @bitmap.equal?(bitmap)
    @bitmap = bitmap
    @src_rect.set(0, 0, bitmap.width, bitmap.height)
  end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-battle-pictures.*?^# <<< retrodex-battle-pictures$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)

# Classes with the lines the correction looks for, written for this test.
GAME = <<~'RUBY'
  class Strip
    attr_reader :step, :source
    def initialize(source, side); @bitmap = @source = source; @side = side; @step = 0; @actualBitmap = Bitmap.new(side, side); draw; end
    def step=(step); @step = step; draw; end
    def bitmap; @actualBitmap; end
    def dispose; @actualBitmap.dispose; end
    def draw
      @actualBitmap.clear
      @actualBitmap.stretch_blt(Rect.new(0, 0, @side, @side), @bitmap, Rect.new(@step * 10, 0, 10, 10))
    end
  end
  class Frames
    attr_accessor :step
    attr_reader :frames
    def initialize(frames); @bitmaps = @frames = frames; @step = 0; @tempBmp = Bitmap.new(20, 20); end
    def box; return 0, 0, 20, 20; end
    def bitmap
      @tempBmp.clear
      # applies constraint if applicable
      x, y, w, h = self.box
      @tempBmp.blt(x, y, @bitmaps[@step], Rect.new(x, y, w, h))
      return @tempBmp
    end
  end
  class Battler
    attr_reader :sprite, :shadow
    attr_accessor :bitmap
    def initialize(bitmap); @bitmap = bitmap; @sprite = Sprite.new; @shadow = Sprite.new; end
    def update
      @sprite.bitmap = @bitmap.bitmap.clone
      @shadow.bitmap=@bitmap.bitmap.clone
    end
  end
  class Picture < Sprite
    def initialize(bitmap); super(); @animatedBitmap = bitmap; end
    def update
      self.bitmap = @animatedBitmap.bitmap.clone
    end
  end
RUBY
eval(RetrodexBattlePictures.fix(GAME) || raise("not changed"), TOPLEVEL_BINDING, "game")
module Own; end
Own.module_eval(GAME, "own")

class BattlePicturesTest < Minitest::Test
  def setup
    Bitmap.clones = Bitmap.draws = 0
  end

  def sheet
    Bitmap.new(100, 10).tap { |b| b.fill_rect(:sheet, object_id) }
  end

  def frames
    (0..3).map { |i| Bitmap.new(20, 20).tap { |b| b.fill_rect(:frame, i) } }
  end

  # The game's own classes and the changed ones, side by side.
  def both(kind)
    source = kind == :Strip ? sheet : frames
    make = ->(from) { b = kind == :Strip ? from.const_get(kind).new(source, 20) : from.const_get(kind).new(source); [b, from::Battler.new(b)] }
    [make.(Object), make.(Own)]
  end

  def assert_like_the_game(ours, own)
    [ours, own].each { |_, b| b.update }
    assert_equal own[1].sprite.bitmap.shows, ours[1].sprite.bitmap.shows
    assert_equal own[1].shadow.bitmap.shows, ours[1].shadow.bitmap.shows
    assert_equal own[1].sprite.src_rect.to_a, ours[1].sprite.src_rect.to_a
    refute_same ours[1].sprite.bitmap, ours[1].shadow.bitmap
    refute_same ours[1].sprite.bitmap, ours[0].bitmap
  end

  %i[Strip Frames].each do |kind|
    define_method("test_#{kind.downcase}_same_pictures_with_one_copy_a_step") do
      ours, own = both(kind)
      3.times { 4.times { |i| 5.times { [ours, own].each { |b, _| b.step = i }; assert_like_the_game(ours, own) } } }
      Bitmap.clones = Bitmap.draws = 0
      40.times { |i| ours[0].step = i / 10; ours[1].update }
      assert_equal 0, Bitmap.clones
      assert_operator Bitmap.draws, :<=, 4
    end

    define_method("test_#{kind.downcase}_changed_source_is_drawn_and_copied_again") do
      ours, own = both(kind)
      assert_like_the_game(ours, own)
      (kind == :Strip ? ours[0].source : ours[0].frames[0]).hue_change(90)
      [ours, own].each { |b, _| b.step = 0 }
      assert_like_the_game(ours, own)
      assert_includes ours[1].sprite.bitmap.shows.inspect, "hue"
    end
  end

  def test_what_a_move_draws_on_the_pokemon_lasts_as_in_the_game
    ours, own = both(:Strip)
    assert_like_the_game(ours, own)
    [ours, own].each { |_, b| b.sprite.bitmap.clear; b.shadow.bitmap.fill_rect(:dark) }
    assert_empty ours[1].sprite.bitmap.shows
    assert_like_the_game(ours, own)
  end

  def test_drawing_on_the_pokemon_does_not_touch_the_shadow
    ours, = both(:Strip)
    ours[1].update
    before = ours[1].shadow.bitmap.shows.dup
    ours[1].sprite.bitmap.clear
    assert_equal before, ours[1].shadow.bitmap.shows
  end

  def test_a_thrown_away_copy_is_made_again
    ours, own = both(:Strip)
    assert_like_the_game(ours, own)
    ours[1].sprite.bitmap.dispose
    assert_like_the_game(ours, own)
    refute ours[1].sprite.bitmap.disposed?
  end

  def test_drawing_on_the_shared_bitmap_shows
    ours, own = both(:Strip)
    assert_like_the_game(ours, own)
    [ours, own].each { |b, _| b.bitmap.fill_rect(:mark) }
    assert_like_the_game(ours, own)
    [ours, own].each { |b, _| b.step = 0 }
    assert_like_the_game(ours, own)
    refute_includes ours[1].sprite.bitmap.shows.inspect, "mark"
  end

  def test_the_whole_picture_shows_again_after_a_part_of_it
    ours, own = both(:Strip)
    assert_like_the_game(ours, own)
    [ours, own].each { |_, b| b.sprite.src_rect.set(0, 0, 20, 5) }
    assert_like_the_game(ours, own)
    assert_equal [0, 0, 20, 20], ours[1].sprite.src_rect.to_a
  end

  def test_another_pokemon_leaves_the_old_copies
    ours, = both(:Strip)
    4.times { |i| ours[0].step = i; ours[1].update }
    assert_equal 4, ours[1].sprite.instance_variable_get(:@retrodex_pictures).list.size
    ours[1].bitmap = Strip.new(sheet, 20)
    ours[1].update
    assert_equal 1, ours[1].sprite.instance_variable_get(:@retrodex_pictures).list.size
  end

  def test_large_long_animations_keep_a_limited_number
    strip = Strip.new(sheet, 500)
    battler = Battler.new(strip)
    30.times { |i| strip.step = i; battler.update; assert_equal strip.bitmap.shows, battler.sprite.bitmap.shows }
    assert_operator battler.sprite.instance_variable_get(:@retrodex_pictures).list.size, :<=, RetrodexBattlePictures::ROOM / 250_000 + 1
    Bitmap.clones = 0
    5.times { battler.update }
    assert_equal 0, Bitmap.clones
  end

  def test_pictures_of_the_menus
    picture = Picture.new(strip = Strip.new(sheet, 20))
    3.times { |n| 4.times { |i| strip.step = i; picture.update; assert_equal strip.bitmap.shows, picture.bitmap.shows } }
    assert_equal 4, Bitmap.clones
  end

  def test_only_the_known_lines_are_changed
    fixed = RetrodexBattlePictures.fix(GAME)
    assert_equal GAME.count("\n"), fixed.count("\n")
    refute_includes fixed, ".clone"
    refute_includes fixed, "Bitmap.clear"
    assert_equal fixed.gsub("\n", "\r\n"), RetrodexBattlePictures.fix(GAME.gsub("\n", "\r\n"))
    assert_nil RetrodexBattlePictures.fix(fixed)
    assert_nil RetrodexBattlePictures.fix("@actualBitmap.clear\nputs 1\n@actualBitmap.blt(0, 0, a, b)\nx.bitmap = y.bitmap.clone\n")
    assert_nil RetrodexBattlePictures.fix(nil)
  end
end

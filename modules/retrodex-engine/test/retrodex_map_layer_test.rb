# Tests for the ground of the map (win32_wrap.rb, section retrodex-map-layer).
# A small class of our own stands for the game's: it always draws the whole
# picture. The changed one has to show the same after every step.
# Run: ruby modules/retrodex-engine/test/retrodex_map_layer_test.rb
require "minitest/autorun"

module System
  LOG = []
  def self.puts(s) LOG << s.to_s end
end
module Graphics
  class << self
    attr_accessor :frame_count
  end
  self.frame_count = 0
end
class Rect
  attr_reader :x, :y, :width, :height
  def initialize(x, y, w, h) = set(x, y, w, h)
  def set(x, y, w, h) = (@x, @y, @width, @height = x, y, w, h)
end
Color = Struct.new(:red, :green, :blue, :alpha)
class Bitmap
  attr_reader :width, :height, :rows
  class << self
    attr_accessor :copies
  end
  def initialize(w, h)
    @width, @height = w, h
    @rows = Array.new(h) { Array.new(w, 0) }
  end
  def clear = @rows.each { |r| r.fill(0) }
  def dispose = @rows = nil
  def fill_rect(x, y, w, h, _color) = each_pixel(x, y, w, h) { |px, py, *| @rows[py][px] = 0 }
  def blt(x, y, from, rect)
    Bitmap.copies += 1
    each_pixel(x, y, rect.width, rect.height) do |px, py, i, j|
      sx, sy = rect.x + i, rect.y + j
      next if sx < 0 || sy < 0 || sx >= from.width || sy >= from.height
      v = from.rows[sy][sx]
      @rows[py][px] = v if v != 0
    end
  end
  def each_pixel(x, y, w, h)
    h.times { |j| w.times { |i| yield x + i, y + j, i, j if x + i >= 0 && y + j >= 0 && x + i < @width && y + j < @height } }
  end
end
Bitmap.copies = 0
MapData = Struct.new(:xsize, :ysize, :zsize, :ids) do
  def [](x, y, z) = x < 0 || y < 0 || x >= xsize || y >= ysize ? nil : ids[(z * ysize + y) * xsize + x]
end
Layer = Struct.new(:bitmap)
View = Struct.new(:rect)
class Autotiles < Array
  attr_accessor :changed
end

class Ground
  FRAMES = [1, 3]
  attr_reader :layer0

  def initialize(map, tileset, water, fully)
    @map_data, @tileset, @water = map, tileset, water
    @viewport = View.new(Rect.new(0, 0, 128, 96))
    @layer0 = Layer.new(Bitmap.new(256, 224))
    @tileWidth = @tileHeight = 32
    @autotiles = Autotiles.new
    @priorities = Hash.new(0).merge(390 => 1)
    @framecount = FRAMES
    @autotileInfo = []
    @firsttime = true
    @fullyrefreshedautos = fully
    @prioautotiles = []
    map.ysize.times { |y| map.xsize.times { |x| @prioautotiles << [x, y] if (0...map.zsize).any? { |z| (96...144).cover?(map[x, y, z]) } } }
  end

  def autotileFrame(id) = (frames = FRAMES[id / 48 - 1]) ? Graphics.frame_count / 15 % frames : -1
  def bltAutotile(bitmap, x, y, id, frame) = bitmap.blt(x, y, @water, Rect.new(frame * 32, (id / 48 - 1) * 32, 32, 32))

  def whole
    @oxLayer0, @oyLayer0 = @ox - 64, @oy - 56
    @firsttime = false
    @layer0.bitmap.clear
    @map_data.ysize.times do |y|
      @map_data.xsize.times do |x|
        @map_data.zsize.times do |z|
          id = @map_data[x, y, z]
          next if id < 48 || @priorities[id] != 0
          px, py = x * 32 - @oxLayer0, y * 32 - @oyLayer0
          next if px <= -32 || py <= -32 || px >= 256 || py >= 224
          if id < 384
            bltAutotile(@layer0.bitmap, px, py, id, autotileFrame(id))
          else
            @layer0.bitmap.blt(px, py, @tileset, Rect.new(((id - 384) & 7) * 32, ((id - 384) >> 3) * 32, 32, 32))
          end
        end
      end
    end
  end

  def at(x, y)
    @ox, @oy = x, y
    whole
  end

  def seen
    x, y = @ox - @oxLayer0, @oy - @oyLayer0
    @layer0.bitmap.rows[y, 96].map { |r| r[x, 128] }
  end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-map-layer.*?^# <<< retrodex-map-layer$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)

class QuickGround < Ground
  include RetrodexMapLayer
  attr_reader :wholes

  def whole
    @wholes = @wholes.to_i + 1
    super
  end

  def at(x, y)
    @ox, @oy = x, y
    if Graphics.frame_count % 15 == 0
      @autotileInfo.each_with_index { |b, id| b && (b.clear; bltAutotile(b, 0, 0, id, autotileFrame(id))) }
      retrodex_moving_ground
    end
    retrodex_follow
    px, py = x - @oxLayer0.to_i, y - @oyLayer0.to_i
    whole if @firsttime || px < 0 || py < 0 || px + 128 > 256 || py + 96 > 224
    retrodex_ground_out_of_sight
  end
end

class RetrodexMapLayerTest < Minitest::Test
  def setup
    System::LOG.clear
    Graphics.frame_count = 0
    dice = Random.new(4)
    paint = ->(w, h) { Bitmap.new(w, h).tap { |b| b.rows.each { |r| r.map! { dice.rand(4) == 0 ? 0 : dice.rand(1..99) } } } }
    ids = Array.new(24 * 20 * 2) { [0, 384 + dice.rand(16), 390, 48 + dice.rand(96)][dice.rand(4)] }
    @parts = [MapData.new(24, 20, 2, ids), paint.(256, 64), paint.(96, 64)]
  end

  # Right, down, left, up, across; past the edge of the map; a jump.
  WALK = ([[8, 0]] * 40 + [[0, 8]] * 40 + [[-8, 0]] * 60 + [[-5, -7]] * 25 + [[3, 0]] * 20 + [[300, 200]] + [[0, -4]] * 30)

  def test_every_step_shows_the_same
    [true, false].each do |fully|
      right, quick = Ground.new(*@parts, fully), QuickGround.new(*@parts, fully)
      x, y = 40, 40
      WALK.each_with_index do |(dx, dy), i|
        Graphics.frame_count += 1
        x, y = x + dx, y + dy
        [right, quick].each { |g| g.at(x, y) }
        assert right.seen == quick.seen, "step #{i} at #{x}, #{y}"
      end
      assert_operator quick.wholes, :<=, 3, "drawn whole only at the start and after a jump"
    end
    assert_empty System::LOG
  end

  def test_no_step_copies_the_whole_picture
    quick = QuickGround.new(*@parts, true)
    quick.at(40, 40)
    most = 40.times.map do |i|
      Graphics.frame_count = i + 1
      Bitmap.copies = 0
      quick.at(40 + i * 8, 40)
      (i + 1) % 15 == 0 ? 0 : Bitmap.copies
    end.max
    assert_operator most, :<, 80
  end

  # The tallest tilesets, cut in columns side by side: the game's own copy.
  module Columns
    TILESET_WIDTH = 256
    def self.blitVWrappedPixels(x, y, bitmap, tileset, rect)
      bitmap.blt(x, y, tileset, Rect.new(rect.x + rect.y / 32 * 256, 0, 32, 32))
      rect.set(0, 0, 0, 0)
    end
  end

  def test_a_tileset_cut_in_columns_shows_the_same
    map, tileset, water = @parts
    wide = Bitmap.new(512, 32)
    2.times { |i| wide.blt(i * 256, 0, tileset, Rect.new(0, i * 32, 256, 32)) }
    Object.const_set(:VWrap, Columns)
    right, quick = Ground.new(map, tileset, water, false), QuickGround.new(map, wide, water, false)
    quick.define_singleton_method(:whole) { @tileset = tileset; super(); @tileset = wide }
    30.times do |i|
      Graphics.frame_count += 1
      [right, quick].each { |g| g.at(40 + i * 8, 40 + i * 4) }
      assert right.seen == quick.seen, "step #{i}"
    end
    assert_equal 1, quick.wholes
  ensure
    Object.send(:remove_const, :VWrap)
  end

  # Taller than the graphics chip takes: each tile leaves it only once.
  def test_a_tileset_too_tall_for_the_chip_shows_the_same
    dice = Random.new(9)
    ids = Array.new(24 * 20 * 2) { dice.rand(5) == 0 ? 48 + dice.rand(96) : 384 + dice.rand(800) }
    map, water = MapData.new(24, 20, 2, ids), @parts[2]
    tall = Bitmap.new(256, 100 * 32).tap { |b| b.rows.each { |r| r.map! { dice.rand(4) == 0 ? 0 : dice.rand(1..99) } } }
    right, quick = Ground.new(map, tall, water, true), QuickGround.new(map, tall, water, true)
    tall.define_singleton_method(:mega?) { true }
    sent = Hash.new(0)
    drawing = false
    quick.define_singleton_method(:retrodex_draw) { |*a| drawing = true; super(*a); drawing = false }
    count = Module.new do
      define_method(:blt) do |x, y, from, rect|
        sent[[rect.x, rect.y]] += 1 if drawing && from.equal?(tall)
        super(x, y, from, rect)
      end
    end
    Bitmap.prepend(count)
    x, y = 40, 40
    WALK.each_with_index do |(dx, dy), i|
      Graphics.frame_count += 1
      x, y = x + dx, y + dy
      [right, quick].each { |g| g.at(x, y) }
      assert right.seen == quick.seen, "step #{i} at #{x}, #{y}"
    end
    assert_operator sent.size, :>, 256, "more than one sheet"
    assert_equal [1], sent.values.uniq
    sheets = quick.instance_variable_get(:@retrodex_sheets)
    assert_equal (sent.size + 255) / 256, sheets.size
    quick.retrodex_drop_spare
    assert sheets.all? { |b| b.rows.nil? }
    # Another tileset: none of the old tiles stay.
    other = @parts[1].dup
    other.define_singleton_method(:mega?) { true }
    into = Bitmap.new(32, 32)
    quick.instance_variable_set(:@tileset, other)
    small = quick.retrodex_small(other, rect = Rect.new(32, 32, 32, 32))
    into.blt(0, 0, small, rect)
    assert_equal other.rows[32, 32].map { |r| r[32, 32] }, into.rows
    assert_empty System::LOG
  end

  # On entering a map the game itself draws all of the picture.
  def test_the_whole_picture_of_a_tall_tileset_sends_each_tile_once
    map, tileset, water = @parts
    tall = Bitmap.new(256, 64).tap { |b| b.blt(0, 0, tileset, Rect.new(0, 0, 256, 64)) }
    tall.define_singleton_method(:mega?) { true }
    tall.define_singleton_method(:disposed?) { false }
    sent = Hash.new(0)
    count = Module.new do
      define_method(:blt) do |x, y, from, rect, *more|
        sent[[rect.x, rect.y]] += 1 if from.equal?(tall)
        super(x, y, from, rect, *more)
      end
    end
    Bitmap.prepend(count)
    right, quick = Ground.new(map, tileset, water, true), QuickGround.new(map, tall, water, true)
    [[40, 40], [300, 200], [8, 96]].each do |x, y|
      right.at(x, y)
      quick.instance_variable_set(:@ox, x)
      quick.instance_variable_set(:@oy, y)
      quick.retrodex_from_sheets { quick.whole }
      assert_equal right.layer0.bitmap.rows, quick.layer0.bitmap.rows
    end
    assert_equal [1], sent.values.uniq
    # After that the picture copies as any other.
    quick.layer0.bitmap.blt(0, 0, tall, Rect.new(0, 0, 32, 32))
    assert_equal 2, sent[[0, 0]]
  end

  def test_an_error_leaves_it_to_the_game
    quick = QuickGround.new(*@parts, true)
    quick.at(40, 40)
    quick.define_singleton_method(:retrodex_draw) { |*| raise "no" }
    right = Ground.new(*@parts, true)
    20.times do |i|
      Graphics.frame_count += 1
      [right, quick].each { |g| g.at(40 + i * 8, 40) }
      assert right.seen == quick.seen, "step #{i}"
    end
    assert_equal ["[Retrodex] map ground drawn as before: RuntimeError: no"], System::LOG
  end

  # The way of every other game: nothing in its script is known but the names.
  # Its class is changed again later, by a script that keeps the first method.
  GAME = <<~'RUBY'
    class CustomTilemap < Ground
      attr_reader :wholes, :painted
      def autotileNumFrames(id) = FRAMES[id / 48 - 1]
      def shown? = true
      def dispose = @layer0.bitmap.dispose
      def at(x, y)
        @ox, @oy = x, y
        update
      end
      def update
        refreshLayer0
        (repaintAutotiles; refreshLayer0(true)) if Graphics.frame_count % 15 == 0
      end
      def refresh(autotiles=false) = refreshLayer0(autotiles)
      def repaintAutotiles
        @autotileInfo.each_with_index { |b, id| b && (@painted = id; b.clear; bltAutotile(b, 0, 0, id, autotileFrame(id))) }
      end
      def refreshLayer0(autotiles=false)
        px, py = @ox - @oxLayer0.to_i, @oy - @oyLayer0.to_i
        return if !autotiles && !@firsttime && px >= 0 && py >= 0 && px + 128 <= 256 && py + 96 <= 224
        @wholes = @wholes.to_i + 1
        whole
      end
    end
  RUBY
  AGAIN = <<~'RUBY'
    class CustomTilemap
      alias first_way refreshLayer0
      def refreshLayer0(autotiles=false) = first_way(autotiles)
    end
  RUBY

  # With jumps, some of them over the frame at which the moving tiles move on.
  def test_any_game_shows_the_same
    [[true, 1], [false, 1], [true, 12], [false, 12]].each do |fully, jump|
      script = RetrodexMapLayer.fix(GAME)
      assert_equal GAME.count("\n"), script.count("\n")
      assert_nil RetrodexMapLayer.fix(script)
      [script, RetrodexMapLayer.fix(AGAIN)].each { |x| eval(x, TOPLEVEL_BINDING) }
      Graphics.frame_count = 0
      right, quick = Ground.new(*@parts, fully), CustomTilemap.new(*@parts, fully)
      x, y = 40, 40
      WALK.each_with_index do |(dx, dy), i|
        Graphics.frame_count += i % 23 == 22 ? jump : 1
        x, y = x + dx, y + dy
        [right, quick].each { |g| g.at(x, y) }
        assert right.seen == quick.seen, "step #{i} at #{x}, #{y}"
      end
      assert_operator quick.wholes, :<=, 3
      assert_operator quick.painted, :>=, 96, "still ground painted again"
      quick.dispose
      assert_equal ["[Retrodex] map ground drawn a row at a time"], System::LOG
      System::LOG.clear
      Object.send(:remove_const, :CustomTilemap)
    end
  end

  # Trees and roofs: a sprite a tile, showing its piece of the tileset.
  TileSprite = Struct.new(:bitmap, :src_rect)
  class TreeTiles
    include RetrodexMapLayer
    attr_accessor :tileset
    def initialize(tileset) = (@tileset = tileset; @tileSrcWidth = @tileSrcHeight = 32)
    def getRegularTile(sprite, id)
      sprite.bitmap = @tileset if sprite.bitmap != @tileset
      sprite.src_rect.set(((id - 384) & 7) * @tileSrcWidth, ((id - 384) >> 3) * @tileSrcHeight, @tileSrcWidth, @tileSrcHeight)
    end
    prepend RetrodexMapLayer::Tiles
  end

  def piece(sprite)
    into = Bitmap.new(32, 32)
    into.blt(0, 0, sprite.bitmap, sprite.src_rect)
    into.rows
  end

  def test_trees_of_a_tall_tileset_come_from_the_sheets
    dice = Random.new(5)
    tall = Bitmap.new(256, 150 * 32).tap { |b| b.rows.each { |r| r.map! { dice.rand(1..99) } } }
    tall.define_singleton_method(:mega?) { true }
    tall.define_singleton_method(:disposed?) { false }
    sent = Hash.new(0)
    Bitmap.prepend(Module.new { define_method(:blt) { |x, y, from, rect, *m| sent[[rect.x, rect.y]] += 1 if from.equal?(tall); super(x, y, from, rect, *m) } })
    trees = TreeTiles.new(tall)
    sprites = Array.new(40) { TileSprite.new(nil, Rect.new(0, 0, 0, 0)) }
    ids = Array.new(400) { 384 + dice.rand(1200) }
    3.times do
      ids.each_slice(40) do |slice|
        sprites.zip(slice).each do |sprite, id|
          trees.getRegularTile(sprite, id)
          refute sprite.bitmap.equal?(tall)
          sent_before = sent.dup
          want = Bitmap.new(32, 32).tap { |b| b.blt(0, 0, tall, Rect.new(((id - 384) & 7) * 32, ((id - 384) >> 3) * 32, 32, 32)) }.rows
          sent.replace(sent_before)
          assert_equal want, piece(sprite), "tile #{id}"
        end
      end
    end
    assert_equal [1], sent.values.uniq, "each piece sent once"
    assert_empty System::LOG
  end

  def test_trees_of_a_usual_tileset_are_left_as_they_are
    tileset = @parts[1]
    trees = TreeTiles.new(tileset)
    sprite = TileSprite.new(nil, Rect.new(0, 0, 0, 0))
    trees.getRegularTile(sprite, 384 + 9)
    assert sprite.bitmap.equal?(tileset)
    assert_equal [32, 32, 32, 32], [sprite.src_rect.x, sprite.src_rect.y, sprite.src_rect.width, sprite.src_rect.height]
  end

  def test_trees_left_to_the_game_after_an_error
    tall = Bitmap.new(64, 64)
    tall.define_singleton_method(:mega?) { true }
    tall.define_singleton_method(:disposed?) { false }
    trees = TreeTiles.new(tall)
    trees.define_singleton_method(:retrodex_small) { |*| raise "no" }
    sprite = TileSprite.new(nil, Rect.new(0, 0, 0, 0))
    2.times { trees.getRegularTile(sprite, 384) }
    assert sprite.bitmap.equal?(tall)
    assert_equal ["[Retrodex] trees and roofs drawn as before: RuntimeError: no"], System::LOG
  end

  def test_a_class_without_the_methods_is_left_alone
    eval(RetrodexMapLayer.fix("class CustomTilemap\n  def refreshLayer0; 1; end\nend\n"), TOPLEVEL_BINDING)
    2.times { assert_equal 1, CustomTilemap.new.refreshLayer0 }
    assert_equal 1, System::LOG.size
    assert_match(/left as it is: no refresh, update/, System::LOG[0])
  ensure
    Object.send(:remove_const, :CustomTilemap)
  end
end

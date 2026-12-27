# Tests for the ground of Insurgence's maps in perspective (preload, section
# retrodex-insurgence, module RetrodexHM7): the picture on the screen must be the
# map's, and no frame of a walk may draw a large part of it.
# Run: ruby modules/retrodex-engine/test/retrodex_perspective_test.rb
require "minitest/autorun"

PRELOAD = ENV["PRELOAD"] || File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
CODE = File.read(PRELOAD, encoding: "utf-8")[/^module RetrodexHM7\n.*?^end\n/m]

class Rect
  attr_reader :x, :y, :width, :height
  def initialize(*a) set(*a) end
  def set(x, y, width, height) @x, @y, @width, @height = x, y, width, height end
end
Color = Struct.new(:red, :green, :blue, :alpha)

# A bitmap that remembers, for each 16x16 piece, what was drawn there in order.
class Bitmap
  class << self; attr_accessor :copies, :alive; end
  attr_reader :width, :height, :pieces
  def initialize(width, height)
    @width, @height = width, height
    @pieces = Hash.new([].freeze)
    Bitmap.alive += 1
  end
  def blt(x, y, from, rect, _opacity = 255)
    raise "disposed" if @gone || from.disposed?
    Bitmap.copies += 1
    (rect.height / 16).times do |j|
      (rect.width / 16).times do |i|
        got = from.pieces[[rect.x / 16 + i, rect.y / 16 + j]]
        here = [x / 16 + i, y / 16 + j]
        raise "outside" if here[0] * 16 >= width || here[1] * 16 >= height
        @pieces[here] += got unless got.empty?
      end
    end
  end
  def set_pixel(*) end
  def disposed?; @gone; end
  def dispose
    raise "twice" if @gone
    @gone = true
    Bitmap.alive -= 1
  end
end

class Sprite
  attr_accessor :bitmap, :x, :y, :z, :ox, :oy, :zoom_x, :zoom_y, :visible, :opacity, :blend_type
  attr_reader :src_rect
  def initialize(_viewport) @src_rect = Rect.new(0, 0, 0, 0) end
  def dispose; end
end

module RPG; Tileset = Struct.new(:tileset_name, :autotile_names); end

# Four copies for a tile of water, one for the others, as in the game.
class TileDrawingHelper
  def self.fromTileset(_set) new end
  def piece(id, i, j)
    from = Bitmap.new(16, 16)
    from.pieces[[0, 0]] = [[id, i, j]]
    from
  end
  def bltTile(bitmap, x, y, id)
    if id < 384
      return if id < 48
      4.times do |n|
        from = piece(id, n % 2, n / 2)
        bitmap.blt(x + n % 2 * 16, y + n / 2 * 16, from, Rect.new(0, 0, 16, 16))
        from.dispose
      end
    else
      from = Bitmap.new(32, 32)
      4.times { |n| from.pieces[[n % 2, n / 2]] = [[id, n % 2, n / 2]] }
      bitmap.blt(x, y, from, Rect.new(0, 0, 32, 32))
      from.dispose
    end
  end
  def dispose; end
end

module Graphics
  def self.width; 512; end
  def self.height; 384; end
end
eval(CODE, TOPLEVEL_BINDING, PRELOAD)

class PerspectiveTest < Minitest::Test
  GameMap = Struct.new(:width, :height, :data, :tileset_name, :autotile_names, :display_x, :display_y)
  Temp = Struct.new(:cos_alpha, :sin_alpha, :zoom_sprites, :pivot, :distance_h)
  Loop = Struct.new(:hm7_loop_x, :hm7_loop_y)

  # Water nearly everywhere, with an island's tiles above it.
  class Tiles
    def initialize(width, height) @width, @height = width, height end
    def [](x, y, layer)
      return nil if x >= @width || y >= @height
      seed = x * 7919 + y * 104_729 + layer * 31
      return 48 + seed % 336 if layer == 0
      seed % 5 == 0 ? (seed % 2 == 0 ? 48 + seed % 336 : 384 + seed % 900) : 0
    end
  end

  def setup
    Bitmap.copies = Bitmap.alive = 0
  end

  def map(width, height, x, y, looped: false, angle: 0.9)
    $game_map = GameMap.new(width, height, Tiles.new(width, height), "", [], x * 4, y * 4)
    $game_system = Loop.new(looped, looped)
    $game_temp = Temp.new((Math.cos(angle) * 2048).to_i, (Math.sin(angle) * 2048).to_i, 1.0, 256, 480)
    @view = RetrodexHM7::View.new(nil)
  end

  # Each piece of ground that the screen shows is the map's.
  def check
    wide, high = $game_map.width, $game_map.height
    middle = $game_map.display_x / 4 + 320
    top = $game_map.display_y / 4 + $game_temp.pivot
    shown = @view.instance_variable_get(:@strips).select(&:visible)
    lines = @view.instance_variable_get(:@rows).to_h { |y, line, rows, _| [y, [top + line, rows]] }
    refute_empty shown
    shown.each do |s|
      refute s.bitmap.disposed?
      line, rows = lines[s.y]
      assert_equal rows, s.src_rect.height
      cx = (middle - s.ox) / RetrodexHM7::CHUNK
      from = [(middle - 320 / s.zoom_x).floor, cx * RetrodexHM7::CHUNK].max
      upto = [(middle + (Graphics.width - 320) / s.zoom_x).ceil, (cx + 1) * RetrodexHM7::CHUNK].min - 1
      [s.src_rect.y, s.src_rect.y + rows - 1].uniq.each do |py|
        gy = line + py - s.src_rect.y
        (from.div(16)..upto.div(16)).each do |px|
          x, y = px.div(2), gy.div(32)
          x %= wide if $game_system.hm7_loop_x
          y %= high if $game_system.hm7_loop_y
          ids = 3.times.map { |k| $game_map.data[x, y, k] }.compact.select { |id| id >= 48 }
          want = ids.map { |id| [id, px % 2, gy.div(16) % 2] }
          got = s.bitmap.pieces[[px - cx * RetrodexHM7::CHUNK / 16, py / 16]]
          assert_equal want, got, "piece #{px}, line #{gy}" unless want == got
        end
      end
    end
  end

  def walk(steps, dx, dy)
    most = 0
    steps.times do |i|
      $game_map.display_x += dx * 4
      $game_map.display_y += dy * 4
      before = Bitmap.copies
      @view.draw([])
      @view.prepare if @view.respond_to?(:prepare)
      most = [most, Bitmap.copies - before].max
      check if i % 40 == 0
    end
    most
  end

  def test_walk_in_every_direction
    map(200, 200, 2900, 2900)
    @view.draw([])
    check
    most = { down: [0, 4], right: [4, 0], up: [0, -4], left: [-4, 0], slant: [8, 8] }.to_h { |name, (x, y)| [name, walk(400, x, y)] }
    puts most if ENV["PRINT"]
    assert_operator most.values.max, :<, 500, most.inspect
  end

  def test_edges_of_the_map
    map(50, 45, 0, 0)
    @view.draw([])
    check
    walk(150, 8, 8)
    walk(150, -8, -8)
  end

  def test_map_that_goes_round
    map(60, 60, 0, 0, looped: true)
    @view.draw([])
    check
    walk(300, 8, 0)
    walk(300, 0, -8)
  end

  # A view so wide that it needs more squares than are kept.
  def test_squares_on_the_screen_stay
    map(200, 200, 2900, 2900, angle: 1.2)
    $game_temp.zoom_sprites = 0.2
    @view.draw([])
    check
    walk(60, 16, 16)
  end

  def test_all_is_freed
    map(100, 100, 600, 600)
    walk(100, 8, 0)
    @view.dispose
    assert_equal 0, Bitmap.alive
  end
end

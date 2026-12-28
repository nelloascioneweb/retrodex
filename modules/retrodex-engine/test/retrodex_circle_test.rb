# Tests for the circles of Luka S.J.'s utilities and Elite Battle (win32_wrap.rb,
# section retrodex-circle): all the points given at once, the same picture.
# Run: ruby modules/retrodex-engine/test/retrodex_circle_test.rb
require "minitest/autorun"
require "zlib"

# The engine's own bitmap is not used: this one keeps points as the engine does
# (a point past the edge changes nothing) and counts how it is drawn.
class CircleBitmap
  Color = Struct.new(:red, :green, :blue, :alpha)
  attr_reader :width, :height, :points, :uploads, :singles
  attr_accessor :hires
  def initialize(width, height, fill = 0)
    @width, @height, @uploads, @singles = width, height, 0, 0
    @points = Array.new(width * height, fill)
  end
  def clear; @points = Array.new(width * height, 0); end
  def raw_data; @points.pack("V*"); end
  def raw_data=(raw); @uploads += 1; @points = raw.unpack("V*"); raise "size" if @points.size != width * height; end
  def set_pixel(x, y, c)
    @singles += 1
    return if x < 0 || y < 0 || x >= width || y >= height
    @points[y * width + x] = [c.red, c.green, c.blue, c.alpha].map { |v| v.to_f.clamp(0, 255).to_i }.pack("C4").unpack1("V")
  end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-circle.*?^# <<< retrodex-circle$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)

# The two ways the games write it, with a class around them for this test.
LUKA_GAME = <<~'RUBY'
  class CircleBitmap
    Color = ::CircleBitmap::Color
    def drawCircle(color=Color.new(255,255,255),r=(self.width/2),tx=(self.width/2),ty=(self.height/2),hollow=false)
      # basic circle formula
      # (x - tx)**2 + (y - ty)**2 = r**2
      for x in 0...self.width
        f = (r**2 - (x - tx)**2)
        next if f < 0
        y1 = -Math.sqrt(f).to_i + ty
        y2 =  Math.sqrt(f).to_i + ty
        if hollow
          self.set_pixel(x,y1,color)
          self.set_pixel(x,y2,color)
        else
          for y in y1..y2
            self.set_pixel(x,y,color)
          end
        end
      end
    end
  end
RUBY

CLEAR_GAME = <<~'RUBY'
  class CircleBitmap
    Color = ::CircleBitmap::Color
    def drawCircle(color=Color.new(255,255,255),r=(self.width/2),tx=(self.width/2),ty=(self.height/2),hollow=false)
      self.clear
      # basic circle formula
      # (x - tx)**2 + (y - ty)**2 = r**2
      for x in 0...self.width
        y1 = -Math.sqrt(r**2 - (x - tx)**2).to_i + ty
        y2 =  Math.sqrt(r**2 - (x - tx)**2).to_i + ty
        if hollow
          self.set_pixel(x,y1,color)
          self.set_pixel(x,y2,color)
        else
          for y in y1..y2
            self.set_pixel(x,y,color)
          end
        end
      end
    end
  end
RUBY

class RetrodexCircleTest < Minitest::Test
  WHITE = CircleBitmap::Color.new(255.0, 255.0, 255.0, 255.0)
  SHADE = CircleBitmap::Color.new(25.0, 75.5, 183.9, 128.0)

  # A copy of CircleBitmap with the game's method, as written or as corrected.
  def kind(source)
    space = Module.new
    space.const_set(:CircleBitmap, Class.new(CircleBitmap))
    space.module_eval(source)
    space.const_get(:CircleBitmap)
  end

  def fixed(source)
    out = RetrodexCircle.fix(source)
    refute_nil out
    out
  end

  def test_same_picture_one_upload_no_single_points
    [LUKA_GAME, CLEAR_GAME].each do |game|
      before = kind(game)
      after = kind(fixed(game))
      [[222, 222], [167, 167], [40, 40], [41, 30], [30, 41], [1, 1], [2, 2]].each do |w, h|
        [[], [SHADE], [WHITE, w / 2, w / 2, h / 2, true], [SHADE, 5, w / 2, h / 2], [SHADE, w / 2 + 3, w / 2 - 1, h / 2 + 2, true]].each do |args|
          next if game == CLEAR_GAME && args[1] && (0...w).any? { |x| args[1]**2 - (x - args[2])**2 < 0 }
          a = before.new(w, h, 0x11223344)
          b = after.new(w, h, 0x11223344)
          ra = a.drawCircle(*args)
          rb = b.drawCircle(*args)
          assert_equal a.points, b.points, "#{w}x#{h} #{args.inspect}"
          assert_equal ra, rb
          assert_equal 1, b.uploads
          assert_equal 0, b.singles
        end
      end
    end
  end

  def test_the_mega_evolution_circle_is_one_upload_instead_of_38668_points
    a = kind(LUKA_GAME).new(222, 222)
    a.drawCircle
    assert_equal 38_668, a.singles
    b = kind(fixed(LUKA_GAME)).new(222, 222)
    b.drawCircle
    assert_equal [0, 1], [b.singles, b.uploads]
    assert_equal a.points, b.points
  end

  def test_lines_stay_where_they_were
    [LUKA_GAME, CLEAR_GAME].each do |game|
      out = fixed(game)
      assert_equal game.lines.size, out.lines.size
      assert_includes out, "RetrodexCircle.draw(self, color, r, tx, ty, hollow, :#{game == LUKA_GAME ? 'luka' : 'clear'})"
      assert_nil RetrodexCircle.fix(out)
    end
    assert_includes fixed(LUKA_GAME.gsub("\n", "\r\n")), "RetrodexCircle.draw"
  end

  def test_other_code_is_left_alone
    assert_nil RetrodexCircle.fix(LUKA_GAME.sub("next if f < 0", "next if f < 1"))
    assert_nil RetrodexCircle.fix(CLEAR_GAME.sub("self.clear", "self.clear(1)"))
    assert_nil RetrodexCircle.fix("def drawCircle(cx, cy, numfades, i, cradius, dir = 0)\n  x\nend\n")
    assert_nil RetrodexCircle.fix(nil)
  end

  def test_point_by_point_when_the_picture_cannot_be_read_whole_or_numbers_are_not_whole
    game = kind(LUKA_GAME)
    corrected = kind(fixed(LUKA_GAME))
    a = game.new(30, 30); a.hires = true; a.drawCircle(SHADE)
    b = corrected.new(30, 30); b.hires = true; b.drawCircle(SHADE)
    assert_equal a.points, b.points
    assert_equal [a.singles, 0], [b.singles, b.uploads]
    assert_raises(TypeError) { game.new(30, 30).drawCircle(SHADE, 15, 15.5, 15.5) }
    assert_raises(TypeError) { corrected.new(30, 30).drawCircle(SHADE, 15, 15.5, 15.5) }
  end

  def test_elite_battle_error_where_the_circle_misses_a_column_stays
    game = kind(CLEAR_GAME)
    corrected = kind(fixed(CLEAR_GAME))
    e1 = assert_raises(Math::DomainError) { game.new(20, 20).drawCircle(WHITE, 3) }
    e2 = assert_raises(Math::DomainError) { corrected.new(20, 20).drawCircle(WHITE, 3) }
    assert_equal e1.message, e2.message
  end
end

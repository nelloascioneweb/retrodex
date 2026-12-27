# Tests for the turning badge of "Fancy Badges" (win32_wrap.rb, section
# retrodex-badge): one picture handed over whole, the same as copy by copy.
# Run: ruby modules/retrodex-engine/test/retrodex_badge_test.rb
require "minitest/autorun"
require "zlib"

# A bitmap that stretches, cuts and mixes as the engine does, one copy at a time.
class BadgeBitmap
  Rect = Struct.new(:x, :y, :width, :height) do
    def self.of(*a); new(*a.map(&:to_i)); end
  end
  attr_reader :width, :height, :copies, :uploads
  attr_accessor :hires
  class << self; attr_accessor :broken; end
  def initialize(w, h); @width, @height, @copies, @uploads = w.to_i, h.to_i, 0, 0; clear; end
  def clear; @p = Array.new(@width * @height, 0); @t = Array.new(@width * @height, false); end
  def raw_data; @p.pack("V*"); end
  def raw_data=(raw); raise 'no memory' if self.class.broken; @uploads += 1; @p = raw.unpack("V*"); raise "size" if @p.size != @width * @height; end
  def points; @p; end
  def at(x, y); @p[y * @width + x]; end

  def cut(pos, len, room, from, size)
    return nil if len <= 0
    return [pos, len, from, size] if pos >= 0 && pos + len < room
    return nil if pos >= room || pos + len < 0
    d, dl, s, sl = pos, len, 0.0, size.to_f
    if (over = d + dl - room) > 0
      c = over / dl.to_f * sl; dl -= over; sl -= c
    end
    if d < 0
      c = d / dl.to_f * sl; dl += d; d = 0; s -= c; sl += c
    end
    dl == 0 || sl.round == 0 ? nil : [d, dl, from + s.round, sl.round]
  end

  def stretch_blt(to, src, from)
    @copies += 1
    x, w, sx, sw = cut(to.x, to.width, @width, from.x, from.width)
    y, h, sy, sh = cut(to.y, to.height, @height, from.y, from.height)
    return unless x && y
    over = (y...y + h).any? { |j| (x...x + w).any? { |i| @t[j * @width + i] } }
    h.times do |j|
      w.times do |i|
        v = src.at(sx + (2 * i + 1) * sw / (2 * w), sy + (2 * j + 1) * sh / (2 * h))
        k = (y + j) * @width + x + i
        @p[k] = over ? mix(v, @p[k]) : v
        @t[k] = true
      end
    end
  end

  def mix(s, d)
    a, b = (s >> 24) / 255.0, (d >> 24) / 255.0
    r = a + b * (1 - a)
    return s if r == 0
    [0, 8, 16].sum { |k| ((a * (s >> k & 255) + b * (1 - a) * (d >> k & 255)) / r).round << k } | ((r * 255).round << 24)
  end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
SOURCE = File.read(PRELOAD, encoding: "UTF-8")
eval(SOURCE[/^# >>> retrodex-badge.*?^# <<< retrodex-badge$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)

# The lines of a frame as the correction looks for them, with a game around.
FRAME_CODE = <<~'RUBY'.gsub(/^/, "    ")
  badge_f.bitmap.clear
  badge_s.bitmap.clear
  temp.clear
  side_temp.clear
  points = (isBack ? pointsB : pointsF)[reverse ? 1 : 0] #analyzeBitmap3D(temp,reverse)
  ratio1 = splitGradient(1.0,zoom_y,width,reverse)
  ratio2 = splitGradient2(1.0,zoom_s,width_side,reverse)
  y2 = 0
  for y in 0...height
    w = width*zoom_x
    x = (width - w)*0.5
    x = x.floor
    z2 = 1.0 - zoom_x
    w2 = width_side*z2
    if !points[y].nil?
      for l in 0...points[y].length
        o = reverse ? (points[y][l]*zoom_x).floor : (points[y][l]*zoom_x).ceil
        x2 = x + o - (reverse ? w2.ceil : w2.ceil)
        x2 = (reverse ? x2.ceil : x2.ceil) + (reverse ? 0 : 2)
        w2 = w2.ceil
        side_temp.stretch_blt(Rect.new(x2,y,w2,1),side,Rect.new(0,y2,width_side,1))
      end
      y2 += 1
    end
  end
  for x in 0...width
    xs = (x/width.to_f)*width_side
    xs = ((width-1-x)/width.to_f)*width_side if reverse
    xs = xs.floor
    h = (side_temp.height*ratio1[x]*ratio2[xs]).ceil
    y = (side_temp.height - h)*0.5
    y = y.floor
    badge_s.bitmap.stretch_blt(Rect.new(x,y+offset,1,h),side_temp,Rect.new(x,0,1,side_temp.height))
  end
  for y in 0...height
    w = width*zoom_x
    z2 = 1.0 - zoom_x
    w2 = width_side*z2
    x = (width - w)*0.5 - (reverse ? w2 : 0).floor
    x = reverse ? x.ceil : x.floor
    temp.stretch_blt(Rect.new(x,y+offset,w,1),isBack ? back : front,Rect.new(0,y,width,1))
  end
  for x in 0...width
    h = temp.height*ratio1[x]
    y = (temp.height - h)*0.5
    y = y.floor
    badge_f.bitmap.stretch_blt(Rect.new(x,y,1,h),temp,Rect.new(x,0,1,temp.height))
  end
RUBY

GAME = "class Badge%s\n  Rect = BadgeBitmap::Rect.dup.tap { |r| r.define_singleton_method(:new) { |*a| BadgeBitmap::Rect.of(*a) } }\n" \
  "  S = Struct.new(:bitmap)\n" + <<~'RUBY' + FRAME_CODE + <<~'RUBY'
  def splitGradient(a, b, frames, reverse = false)
    dif = (a - b) * 0.5 / frames
    a += dif * frames * 0.5 * (reverse ? -1 : 1)
    Array.new(frames) { v = a; a -= dif * (reverse ? -1 : 1); v }
  end
  def splitGradient2(a, b, frames, reverse = false)
    dif = (a - b) / frames
    a -= dif * frames if reverse
    Array.new(frames) { v = a; a += dif * (reverse ? 1 : -1); v }
  end
  def turn(front, back, side, pointsF, pointsB, width_side, frames)
    width = front.width; height = front.height; shown = []
    badge_f = S.new(BadgeBitmap.new(width, height * 1.25)); badge_s = S.new(BadgeBitmap.new(width, height * 1.25))
    temp = BadgeBitmap.new(width, height * 1.25); side_temp = BadgeBitmap.new(width, height)
    offset = (temp.height - height) * 0.25
    zoom_x = zoom_y = 1.0; zoom_s = 0.9; speed = 0.75; k = 1; series = 0; reverse = isBack = false
    for frame in 0...frames
RUBY
      zoom_x -= 0.050*k*speed
      zoom_y -= 0.025*k*speed
      zoom_s += 0.005*k*speed
      k *= -1 if zoom_x <= 0 || zoom_x >= 1
      isBack = !isBack if zoom_x <= 0
      reverse = !reverse if zoom_x <= 0 && k < 0
      series += 1 if zoom_x <= 0 || zoom_x >= 1
      if series > 1
        reverse = false; series = 0; zoom_x = zoom_y = k = 1; zoom_s = 0.9
      end
      shown << [badge_f.bitmap.points.dup, badge_s.bitmap.points.dup]
    end
    [shown, [badge_f, badge_s].map { |b| [b.bitmap.copies, b.bitmap.uploads] }]
  end
end
RUBY

class RetrodexBadgeTest < Minitest::Test
  SIZE, SIDE = 40, 6

  def panel(seed, width = SIZE, clear = false)
    r = Random.new(seed)
    b = BadgeBitmap.new(width, SIZE)
    b.raw_data = Array.new(width * SIZE) { |i|
      x, y = i % width, i / width
      hole = clear && ((x - 20).abs + (y - 20).abs > 17 || (x - 20).abs < 3)
      hole ? 0 : (r.rand(4) == 0 ? r.rand(1..254) : 255) << 24 | r.rand(1 << 24)
    }.pack("V*")
    b
  end

  def ends(b, reverse)
    (0...SIZE).map do |y|
      xs = (0...SIZE).to_a; xs.reverse! if reverse
      last = 0
      a = xs.select { |x| v = b.at(x, y) >> 24; hit = v > 0 && last == 0; last = v; hit }
      a.empty? ? nil : a
    end
  end

  def play(code, name, frames = 115, hires: nil, broken: false)
    Object.send(:remove_const, "Badge#{name}") if Object.const_defined?("Badge#{name}")
    eval(code % name, TOPLEVEL_BINDING)
    f, b, s = panel(1, SIZE, true), panel(2, SIZE, true), panel(3)
    f.hires = hires
    BadgeBitmap.broken = broken
    Object.const_get("Badge#{name}").new.turn(f, b, s, [ends(f, false), ends(f, true)], [ends(b, false), ends(b, true)], SIDE, frames)
  ensure
    BadgeBitmap.broken = false
  end

  def seen(points); points.map { |v| v >> 24 == 0 ? 0 : v }; end

  # Mixed colors may be one step away: the shader and Ruby round on their own.
  def same?(a, b)
    a.zip(b).all? { |p, q| p == q || [0, 8, 16, 24].all? { |k| ((p >> k & 255) - (q >> k & 255)).abs <= 1 } }
  end

  def test_every_frame_is_the_same_picture_without_copies
    fixed = RetrodexBadge.fix(GAME)
    old, = play(GAME, "Old")
    new, work = play(fixed, "New")
    assert_equal [[0, 115], [0, 115]], work
    old.zip(new).each_with_index do |(a, b), i|
      assert same?(seen(a[0]), seen(b[0])), "face, frame #{i}"
      assert same?(seen(a[1]), seen(b[1])), "edge, frame #{i}"
    end
    assert old.map { |a| seen(a[0]) }.uniq.size > 50
  end

  def test_the_game_draws_when_the_picture_cannot_be_read
    new, work = play(RetrodexBadge.fix(GAME), "Hires", 4, hires: true)
    assert_equal play(GAME, "Old", 4)[0], new
    assert_equal [0, 0], work.map(&:last)
    assert work[0][0] > 0
  end

  def test_an_error_leaves_the_scene_to_the_game
    lines = []
    system = Module.new { define_singleton_method(:puts) { |line| lines << line } }
    had = Object.const_defined?(:System) && Object.send(:remove_const, :System)
    Object.const_set(:System, system)
    new, work = play(RetrodexBadge.fix(GAME), "Broken", 6, broken: true)
    assert_equal play(GAME, "Old", 6)[0], new
    assert_equal [0, 0], work.map(&:last)
    assert_equal 1, lines.size
    assert_includes lines[0], "no memory"
  ensure
    Object.send(:remove_const, :System)
    Object.const_set(:System, had) if had
    RetrodexBadge.instance_variable_set(:@failed, nil)
  end

  def test_only_this_code_and_only_once
    fixed = RetrodexBadge.fix(GAME)
    assert_nil RetrodexBadge.fix(fixed)
    assert_nil RetrodexBadge.fix("def x; end")
    assert_nil RetrodexBadge.fix(nil)
    assert_nil RetrodexBadge.fix(GAME.sub("w2 = w2.ceil", "w2 = w2.floor"))
    refute_nil RetrodexBadge.fix(GAME.gsub("\n", "\r\n"))
    twice = RetrodexBadge.fix(GAME + GAME)
    assert_equal 2, twice.scan("unless RetrodexBadge.draw").size
  end

  def test_it_is_among_the_corrections
    assert_includes SOURCE, "[:fix_badge, "
    assert_includes SOURCE, "RetrodexBadge.fix(src)"
  end
end

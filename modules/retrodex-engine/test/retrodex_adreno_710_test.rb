# Tests for the pictures of the Adreno 710 (win32_wrap.rb, section
# retrodex-adreno-710), on a chip that loses what it empties and copies itself.
# Run: ruby modules/retrodex-engine/test/retrodex_adreno_710_test.rb
require "minitest/autorun"
require "tmpdir"

Color = Struct.new(:red, :green, :blue, :alpha)
Rect = Struct.new(:x, :y, :width, :height)

class ChipBitmap
  attr_reader :width, :height, :pixels
  def initialize(w, h = nil)
    raise "no such picture" if w.is_a?(String) && w.empty?
    @width, @height = h ? [w, h] : [4, 4]
    @pixels = Array.new(@width * @height, Color.new(9, 9, 9, 255))
  end
  # The chip's own ways do nothing.
  def clear; self; end
  def clear_rect(*) self; end
  def fill_rect(*) self; end
  def gradient_fill_rect(x, y, w, h, one, two)
    raise "two colours" unless one == two
    h.times { |j| w.times { |i| @pixels[(y + j) * @width + x + i] = one if (0...@width) === x + i && (0...@height) === y + j } }
  end
  def get_pixel(x, y) @pixels[y * @width + x]; end
  # The copy of what is under arrives only when the engine draws it.
  def blt(x, y, source, rect, opacity = 255)
    @pixels.map! { Color.new(1, 2, 3, 255) } if ChipGraphics.smooth_scaling < 2
  end
  def dispose; @disposed = true; end
  def disposed?; @disposed ? true : false; end
end

class ChipSprite
  attr_accessor :bitmap, :x, :z, :opacity
  def dispose; @gone = true; end
  def disposed?; @gone ? true : false; end
end

module ChipGraphics
  class << self; attr_accessor :smooth_scaling, :updates; end
  self.smooth_scaling = 0
  def self.update; self.updates = updates.to_i + 1; end
end

module ChipSystem
  def self.lines; @lines ||= []; end
  def self.puts(line) lines << line; end
  class << self; attr_accessor :android; end
  def self.is_android?; android; end
  def self.is_windows?; false; end
end

module RetrodexReadPictures
  def self.let_go(_bitmap) raise "the chip's own clear"; end
end

# The engine's class under the preload's own Win32API, as in a game.
class Win32API
  class << self; attr_accessor :chip; end
  def initialize(dll, func, *) @real = [dll, func]; end
  def call(name) @real == ["libGLESv2.so", "glGetString"] && name == 0x1F01 ? Win32API.chip : raise("not that"); end
end
MiniFFI = Win32API
module Win32API_Impl; end
PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
WRAPPER = File.read(PRELOAD)[/^def kappatalize.*?(?=^# >>> retrodex-win32-kept)/m] || raise("Win32API not found")
eval(WRAPPER.gsub(/\bSystem\b/, "ChipSystem"), TOPLEVEL_BINDING, PRELOAD)
SECTION = File.read(PRELOAD)[/^# >>> retrodex-adreno-710.*?^# <<< retrodex-adreno-710$/m] || raise("section not found")
CODE = SECTION.gsub(/\b(Bitmap|Graphics|Sprite|System)\b(?!Call)/) { "Chip#{$1}" }
ChipBitmap.class_eval { nil }
eval(CODE, TOPLEVEL_BINDING, PRELOAD)

class RetrodexAdreno710Test < Minitest::Test
  i_suck_and_my_tests_are_order_dependent!

  def test_1_nothing_changes_on_any_other_chip
    ["", "Mali-G925", "Adreno (TM) 610", "Adreno (TM) 7100", "Adreno (TM) 830"].each { |name| RetrodexAdreno710.run(name) }
    refute ChipBitmap.method_defined?(:retrodex_adreno_clear)
    assert_equal 0, ChipGraphics.smooth_scaling
    assert_empty ChipSystem.lines
  end

  def test_1_the_name_of_the_chip_is_read_past_our_win32api
    Win32API.chip = "Adreno (TM) 710"
    assert_equal "", RetrodexAdreno710.chip
    ChipSystem.android = true
    assert_equal "Adreno (TM) 710", RetrodexAdreno710.chip
    assert_match RetrodexAdreno710::CHIP, RetrodexAdreno710.chip
    Win32API.chip = nil
    assert_equal "", RetrodexAdreno710.chip
  ensure
    ChipSystem.android = false
  end

  def test_2_the_chip_of_the_report
    Dir.mktmpdir do |dir|
      ENV["RETRODEX_SAVE_DIR"] = dir
      RetrodexAdreno710.run("Adreno (TM) 710")
      assert_equal '{"enableBlitting": false}', File.read(File.join(dir, "mkxp.json"))
    end
    assert_equal 2, ChipGraphics.smooth_scaling
    RetrodexReadPictures.let_go(nil)
    red = Color.new(200, 0, 0, 255)
    b = ChipBitmap.new(4, 4)
    assert_equal 0, b.get_pixel(0, 0).alpha
    b.fill_rect(1, 1, 2, 2, red)
    assert_equal [0, 200, 200, 0], [0, 1, 2, 3].map { |x| b.get_pixel(x, 1).red }
    b.fill_rect(Rect.new(0, 0, 1, 1), red)
    assert_equal 255, b.get_pixel(0, 0).alpha
    b.clear_rect(Rect.new(0, 0, 2, 2))
    assert_equal [0, 200], [b.get_pixel(1, 1).red, b.get_pixel(2, 1).red]
    b.fill_rect(4, 4, -4, -4, red)
    assert_equal 200, b.get_pixel(3, 0).red
    b.clear
    assert b.pixels.all? { |c| c.alpha == 0 }
    assert_equal 9, ChipBitmap.new("a picture").get_pixel(0, 0).red
  end

  def test_3_the_trial_says_what_it_finds_once
    300.times { ChipGraphics.update }
    assert_equal 300, ChipGraphics.updates
    trial = ChipSystem.lines.grep(/trial/)
    assert_equal ["[Retrodex] Adreno 710 trial: emptied by the chip FAILS, by drawing works; copied as before FAILS, now works"], trial
    assert_equal 2, ChipGraphics.smooth_scaling
  end

  def test_4_the_option_joins_the_others
    Dir.mktmpdir do |dir|
      file = File.join(dir, "mkxp.json")
      File.write(file, "{\n  \"midiSoundFont\": \"a.sf2\"\n}")
      refute RetrodexAdreno710.keep_option(dir)
      assert_equal "{\"enableBlitting\": false,\n  \"midiSoundFont\": \"a.sf2\"\n}", File.read(file)
      assert RetrodexAdreno710.keep_option(dir)
      File.write(file, "{ }")
      refute RetrodexAdreno710.keep_option(dir)
      assert_equal '{"enableBlitting": false }', File.read(file)
      File.write(file, "// by hand\n{}")
      refute RetrodexAdreno710.keep_option(dir)
      assert_equal "// by hand\n{}", File.read(file)
    end
  end
end

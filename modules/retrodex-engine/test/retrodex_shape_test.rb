# Tests for the size of the picture told to the app (win32_wrap.rb, section retrodex-shape).
# Run: ruby modules/retrodex-engine/test/retrodex_shape_test.rb
require "minitest/autorun"

module Graphics
  @size = [640, 480]
  class << self
    def width; @size[0]; end
    def height; @size[1]; end
    def resize_screen(w, h); @size = [w, h]; :engine; end
  end
end

ENV['RETRODEX_SIZE'] = '1x1' # left by the game before
PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-shape.*?^# <<< retrodex-shape$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)

class RetrodexShapeTest < Minitest::Test
  def test_size_is_told_at_the_start_and_at_every_change
    assert_equal '640x480', ENV['RETRODEX_SIZE']
    assert_equal :engine, Graphics.resize_screen(512, 384)
    assert_equal '512x384', ENV['RETRODEX_SIZE']

    # This Gym of Mine keeps the engine's method under another name and writes its own.
    class << Graphics
      alias_method(:kept_by_the_game, :resize_screen)
      def resize_screen(w, h); kept_by_the_game(w * 2, h * 2); end
    end
    Graphics.resize_screen(240, 160)
    assert_equal '480x320', ENV['RETRODEX_SIZE']
  end
end

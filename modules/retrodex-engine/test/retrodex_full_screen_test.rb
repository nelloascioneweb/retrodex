# Tests the retrodex-full-screen section of the preload: F11 on a computer. The
# engine is played by the few methods below.
# Run: ruby modules/retrodex-engine/test/retrodex_full_screen_test.rb
require 'minitest/autorun'

module Graphics
  class << self
    attr_accessor :fullscreen
    def update = nil
  end
end

module System
  SAID = []
  def self.puts(text) = SAID << text
end

$held = []
module RetrodexKeysPage
  APPLE = false
  KEY = ->(k) { $held.include?(k) }
end

module RetrodexControls
  def self.lang = 'it'
end

SOURCE = File.read(File.expand_path('../android/src/main/assets/retrodex/win32_wrap.rb', __dir__), encoding: 'UTF-8')
SECTION = SOURCE[/# >>> retrodex-full-screen.*?# <<< retrodex-full-screen/m]
$RETRODEX_DESKTOP = true
eval(SECTION) # rubocop:disable all
RetrodexFullScreen.run

class FullScreenTest < Minitest::Test
  def setup
    Graphics.fullscreen = false
    System::SAID.clear
    frames([])
  end

  def frames(*held)
    held.map { |keys| $held = keys; Graphics.update; Graphics.fullscreen }
  end

  def test_f11_goes_there_and_back_once_for_each_press
    assert_equal [true, true, true, false, false], frames([:F11], [:F11], [], [:F11], [])
  end

  def test_either_alt_with_either_enter
    [%i[LALT RETURN], %i[RALT RETURN], %i[LALT KP_ENTER], %i[RALT KP_ENTER]].each do |alt, enter|
      Graphics.fullscreen = false
      assert_equal [false, true, true, true], frames([alt], [alt, enter], [alt, enter], []), "#{alt} #{enter}"
    end
  end

  def test_not_an_enter_that_was_already_down
    assert_equal [false] * 4, frames([:RETURN], %i[LALT RETURN], %i[LALT RETURN], [])
    assert_equal [false] * 3, frames([:RETURN], [:RALT], [:F1])
  end

  def test_a_game_with_its_own_full_screen_is_not_asked
    set = Graphics.method(:fullscreen=).unbind
    Graphics.define_singleton_method(:fullscreen=) { |_| raise 'the game was asked' }
    assert_equal [true], frames([:F11])
  ensure
    Graphics.define_singleton_method(:fullscreen=, set)
  end

  def test_never_on_a_phone
    $RETRODEX_DESKTOP = false
    refute RetrodexFullScreen.available?
    assert_equal [false], frames([:F11])
  ensure
    $RETRODEX_DESKTOP = true
  end

  def test_the_words
    assert_equal ['Schermo intero', 'F11'], [RetrodexFullScreen.text, RetrodexFullScreen.key]
    [RetrodexFullScreen::TEXT, RetrodexFullScreen::ALT_ENTER].each { |t| assert_equal %w[it en es fr], t.keys }
    assert_empty System::SAID
  end
end

# Tests the retrodex-keys-page section of the preload: the page of the controls
# over any game. The engine is played by the few methods below.
# Run: ruby modules/retrodex-engine/test/retrodex_keys_page_test.rb
require 'minitest/autorun'
require 'minitest/mock'

class Color
  def initialize(*) = nil
end

class Bitmap
  attr_reader :gone
  def initialize(*) = nil
  def fill_rect(*) = nil
  def clear = nil
  def dispose = @gone = true
end

class Sprite
  LIVE = []
  attr_accessor :bitmap, :x, :y, :z, :zoom_x, :zoom_y
  def initialize(_viewport = nil) = LIVE << self
  def dispose = LIVE.delete(self)
end

class Viewport
  attr_accessor :z
  def initialize(*) = Sprite::LIVE << self
  def dispose = Sprite::LIVE.delete(self)
end

module Graphics
  class << self
    attr_accessor :frame_count, :brightness, :script, :measured

    def fixed_aspect_ratio = :kept
    def fixed_aspect_ratio=(value)
      raise "changed to #{value}" unless value == :kept
      self.measured = measured.to_i + 1
    end

    # One frame: the player's hands move, as the script says.
    def win32wrap_update
      self.frame_count += 1
      Input.hands = script.shift || []
      raise 'the page never closes' if frame_count > 5000
    end

    def update = win32wrap_update
    def freeze = nil
    def transition(*) = nil
    def width = 1024
    def height = 768
  end
end

module RetrodexScreen
  WIDTH = Graphics.method(:width)
  HEIGHT = Graphics.method(:height)
end

module Input
  MOUSELEFT = 38
  LEFT = 4
  RIGHT = 6
  class << self
    attr_accessor :hands, :held, :seen, :mouse_y
    def retrodex_native_update = self.held = hands
    def update = retrodex_native_update
    def pressex?(key) = held.include?(key)
    def press?(button) = held.include?(button)
  end
end
RETRODEX_NATIVE_PRESS = Input.method(:press?)

module System
  class << self
    attr_accessor :window_title
    def set_window_title(text) = @window_title = text
    def show_settings = raise('the window of the engine')
    def puts(text) = raise(text)
  end
end

SOURCE = File.read(File.expand_path('../android/src/main/assets/retrodex/win32_wrap.rb', __dir__), encoding: 'UTF-8')
eval(SOURCE[/^module RetrodexPad\n.*?^end\n/m]) # rubocop:disable all
eval(SOURCE[/^module RetrodexControls\n.*?^end\n/m]) # rubocop:disable all
GAMES = SOURCE[/# >>> retrodex-keys-page.*?# <<< retrodex-keys-page/m] or abort 'section not found'
GAMES[/def self\.games\n(.*?)\n\tend/m, 1].scan(/Retrodex\w+/) do |name|
  rows = eval(SOURCE[/^module #{name}\n.*?^\tROWS = (\{.*?^\t\})/m, 1]) # rubocop:disable all
  Object.const_set(name, Module.new { const_set(:ROWS, rows); define_singleton_method(:game?) { $game == name } })
end
eval(GAMES) # rubocop:disable all

# The speed has its own test: here only whether the game has it, and which.
module RetrodexSpeed
  class << self
    attr_accessor :speed, :free
    def available? = free
    def step(by) = self.speed = (speed - 1 + by) % 3 + 1
  end
end

# A game that puts its own code on top of the engine's, as Essentials does.
$RETRODEX_DESKTOP = true
System.window_title = 'Opalo'
RetrodexKeysPage.run
class Sprite
  def x=(_); raise('the game was asked'); end
  def bitmap=(_); raise('the game was asked'); end
end

class KeysPageTest < Minitest::Test
  def setup
    $game = 'RetrodexOpalo'
    $RETRODEX_FIRST_TIME = false
    Graphics.frame_count = 100
    Graphics.brightness = 40
    Graphics.script = []
    Input.held = Input.hands = []
    Sprite::LIVE.clear
    @drawn = []
    RetrodexSpeed.speed = 1
    RetrodexSpeed.free = false
    Input.mouse_y = 0
  end

  # The game's loop, with what the player holds in each frame.
  def play(*script)
    Graphics.script = script
    draw = ->(_, rows, footer, note:, phone:) { @drawn << [rows, footer, note, phone, Graphics.brightness, Sprite::LIVE.size] }
    seen = []
    RetrodexControls.stub(:draw_page, draw) do
      until Graphics.script.empty?
        Graphics.update
        Input.update
        seen |= Input.held
      end
    end
    assert_empty Sprite::LIVE, 'nothing is left on the screen'
    seen
  end

  def test_the_first_time_it_opens_by_itself_and_only_once
    $RETRODEX_FIRST_TIME = true
    seen = play([], [], [], [:C], [:C], [], [], [], [:Z])
    assert_equal 1, @drawn.size
    rows, footer, note, phone, light, things = @drawn[0]
    assert_equal ['Y', 'Turbo: speed up the game'], rows[4]
    assert_equal [:back, true, 255, 3], [footer, phone, light, things]
    assert_match(/F1/, note)
    refute_includes seen, :C, 'the game does not see the key that closed the page'
    assert_includes seen, :Z
    assert_equal 40, Graphics.brightness
    assert_operator Graphics.frame_count, :<, 107, 'the time played does not count the page'
  end

  def test_f1_opens_and_closes_it
    play([], [:F1], [:F1], [], [:F1], [:F1], [], [], [])
    assert_equal 1, @drawn.size
    assert_nil @drawn[0][2]
    play([:F1], [], [], [:X], [], [], [:F1], [], [], [:ESCAPE], [], [])
    assert_equal 3, @drawn.size
  end

  def test_not_while_the_picture_is_frozen
    $RETRODEX_FIRST_TIME = true
    Graphics.freeze
    play([], [])
    assert_empty @drawn
    Graphics.transition(20)
    play([], [], [], [:C], [], [])
    assert_equal 1, @drawn.size
  end

  def test_the_speed_with_the_arrows
    RetrodexSpeed.free = true
    play([:F1], [:F1], [], [6], [6], [], [6], [], [4], [], [:C], [], [])
    assert_equal 2, RetrodexSpeed.speed
    assert_equal 4, @drawn.size, 'drawn again at each change'
    assert_equal :speed, @drawn[0][0].last[0]
  end

  def test_the_speed_with_a_finger_which_elsewhere_closes_the_page
    RetrodexSpeed.free = true
    # 9 rows of 31 from 60, twice as big: the last from 616 to 678.
    Input.mouse_y = 640
    play([:F1], [:F1], [], [38], [38], [38], [], [38], [], [:C], [], [])
    assert_equal 3, RetrodexSpeed.speed
    Input.mouse_y = 200
    play([:F1], [:F1], [], [], [38], [], [])
    assert_equal 3, RetrodexSpeed.speed
  end

  # The engine measures the finger again only when the aspect ratio is set.
  def test_a_phone_measures_the_finger_again_after_the_game_changed_its_size
    Graphics.measured = 0
    RetrodexSpeed.free = true
    play([:F1], [], [], [:C], [], [])
    assert_equal 0, Graphics.measured, 'a window changes size by itself'
    $RETRODEX_DESKTOP = false
    play([:F1], [], [], [:C], [], [])
    assert_equal 1, Graphics.measured
    assert_equal :kept, Graphics.fixed_aspect_ratio
  ensure
    $RETRODEX_DESKTOP = true
  end

  def test_a_game_with_its_own_speed_has_no_row_and_no_arrows
    play([:F1], [], [6], [], [:C], [], [])
    assert_equal 1, RetrodexSpeed.speed
    refute_includes @drawn[0][0].map(&:first), :speed
  end

  def test_a_game_that_nobody_knows
    $game = nil
    play([:F1], [:F1], [], [], [:C], [], [])
    assert_equal 'Menu or special action', @drawn[0][0][3][1]
  end

  def test_the_games_own_controls_entry_opens_it_too
    Graphics.script = [[], [], [:C], [], []]
    RetrodexControls.stub(:draw_page, ->(*, **) { @drawn << 1 }) { System.show_settings }
    assert_equal [1], @drawn
  end

  def test_the_window_says_which_key
    assert_match(/\AOpalo .*F1: controls\z/, System.window_title)
    System.window_title = System.window_title
    assert_equal 1, System.window_title.scan('F1').size
  end

  def test_the_names_of_this_keyboard
    assert_equal 'Q', RetrodexControls.label('L')
    $RETRODEX_KEYS = { 'L' => 'A', 'R' => 'Z' }
    assert_equal %w[A Z D], %w[L R Y].map { |b| RetrodexControls.label(b) }
  ensure
    $RETRODEX_KEYS = nil
  end

  def test_every_language_has_every_text
    tables = [RetrodexKeysPage::GENERIC, RetrodexXeno::ROWS]
    tables.each { |t| assert_equal [t['en'].map(&:first)], t.values.map { |rows| rows.map(&:first) }.uniq }
    (tables + [RetrodexKeysPage::FIRST, RetrodexKeysPage::TITLE, RetrodexKeysPage::SPEED, RetrodexControls::PC_COLUMNS, RetrodexControls::PC_LONG]).each do |t|
      assert_equal %w[it en es fr], t.keys
    end
    assert_equal [%i[pc pad android ios]], RetrodexKeysPage::FIRST.values.map(&:keys).uniq
  end
end

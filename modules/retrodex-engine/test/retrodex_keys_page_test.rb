# Tests the retrodex-keys-page section of the preload: the page of the controls
# over any game. The engine is played by the few methods below.
# Run: ruby modules/retrodex-engine/test/retrodex_keys_page_test.rb
require 'minitest/autorun'
require 'minitest/mock'

class RGSSError < StandardError; end

class Color
  def initialize(*) = nil
end

class Bitmap
  attr_reader :gone
  alias disposed? gone
  def initialize(*) = nil
  def fill_rect(*) = nil
  def clear = nil
  def font = (@font ||= Struct.new(:name, :size, :bold, :color).new)
  def draw_text(*) = nil
  def text_size(text) = Struct.new(:width).new(text.length * 8)
  def dispose = @gone = true
end

class Sprite
  LIVE = []
  attr_accessor :bitmap, :x, :y, :z, :ox, :oy, :zoom_x, :zoom_y, :visible, :opacity
  def initialize(_viewport = nil) = LIVE << self
  def disposed? = !LIVE.include?(self)
  def dispose = LIVE.delete(self)
end

class Viewport
  attr_accessor :z, :visible
  attr_writer :rect
  def rect = disposed? ? raise(RGSSError, 'disposed viewport') : :engine
  def initialize(*) = Sprite::LIVE << self
  def disposed? = !Sprite::LIVE.include?(self)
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
    def snap_to_bitmap = Sprite::LIVE.grep(Viewport).map(&:visible)
    def width = 1024
    def height = 768
  end
end

module RetrodexScreen
  WIDTH = Graphics.method(:width)
  HEIGHT = Graphics.method(:height)
end

module Input
  C = 13
  B = 12
  MOUSELEFT = 38
  LEFT = 4
  RIGHT = 6
  class << self
    attr_accessor :hands, :held, :seen, :mouse_x, :mouse_y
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
    def puts(text) = (warn(text); raise(text))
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

# The picture filter too: here only its row among the keys.
module RetrodexFilter
  KEY = :F3
  class << self
    attr_accessor :available, :name
    alias available? available
    def texts = { row: 'Picture filter' }
  end
end

# The full screen as well.
module RetrodexFullScreen
  class << self
    attr_accessor :available, :turns, :frames
    alias available? available
    def text = 'Full screen'
    def held? = Input.held.include?(:F11)
    def turn = self.turns = turns.to_i + 1
    def frame = self.frames = frames.to_i + 1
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
# Rejuvenation and Reborn: the place as the game asked for it, nothing in ours.
class Viewport
  def rect = @resized
  def rect=(value)
    @resized = value if value
  end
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
    RetrodexFilter.available = false
    RetrodexFullScreen.available = false
    RetrodexFullScreen.turns = RetrodexFullScreen.frames = 0
    Input.mouse_x = Input.mouse_y = 0
    %i[@mode @until @mouse @down @off].each { |v| RetrodexKeysPanel.instance_variable_set(v, nil) }
    RetrodexKeysPage.instance_variable_set(:@asked, false)
  end

  # The side menu of a phone sends F1.
  def on_a_phone
    $RETRODEX_DESKTOP = false
    yield
  ensure
    $RETRODEX_DESKTOP = true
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
    RetrodexKeysPanel.close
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
    on_a_phone do
      play([], [:F1], [:F1], [], [:F1], [:F1], [], [], [])
      assert_equal 1, @drawn.size
      assert_nil @drawn[0][2]
      play([:F1], [], [], [:X], [], [], [:F1], [], [], [:ESCAPE], [], [])
      assert_equal 3, @drawn.size
    end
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
    on_a_phone do
      RetrodexSpeed.free = true
      play([:F1], [:F1], [], [6], [6], [], [6], [], [4], [], [:C], [], [])
      assert_equal 2, RetrodexSpeed.speed
      assert_equal 4, @drawn.size, 'drawn again at each change'
      assert_equal :speed, @drawn[0][0].last[0]
    end
  end

  def test_the_speed_with_a_finger_which_elsewhere_closes_the_page
    on_a_phone do
      RetrodexSpeed.free = true
      # 9 rows of 31 from 60, twice as big: the last from 616 to 678.
      Input.mouse_y = 640
      play([:F1], [:F1], [], [38], [38], [38], [], [38], [], [:C], [], [])
      assert_equal 3, RetrodexSpeed.speed
      Input.mouse_y = 200
      play([:F1], [:F1], [], [], [38], [], [])
      assert_equal 3, RetrodexSpeed.speed
    end
  end

  # The engine measures the finger again only when the aspect ratio is set.
  def test_a_phone_measures_the_finger_again_after_the_game_changed_its_size
    Graphics.measured = 0
    RetrodexSpeed.free = true
    Graphics.script = [[], [], [:C], [], []]
    RetrodexControls.stub(:draw_page, ->(*, **) {}) { System.show_settings }
    assert_equal 0, Graphics.measured, 'a window changes size by itself'
    $RETRODEX_DESKTOP = false
    play([:F1], [], [], [:C], [], [])
    assert_equal 1, Graphics.measured
    assert_equal :kept, Graphics.fixed_aspect_ratio
  ensure
    $RETRODEX_DESKTOP = true
  end

  def test_a_game_with_its_own_speed_has_no_row_and_no_arrows
    on_a_phone do
      play([:F1], [], [6], [], [:C], [], [])
      assert_equal 1, RetrodexSpeed.speed
      refute_includes @drawn[0][0].map(&:first), :speed
    end
  end

  def test_a_game_that_nobody_knows
    on_a_phone do
      $game = nil
      play([:F1], [:F1], [], [], [:C], [], [])
      assert_equal 'Menu or special action', @drawn[0][0][3][1]
    end
  end

  def test_the_games_own_controls_entry_opens_it_too
    Graphics.script = [[], [], [:C], [], []]
    RetrodexControls.stub(:draw_page, ->(*, **) { @drawn << 1 }) { System.show_settings }
    assert_equal [1], @drawn
  end

  # One frame of the game after another, with the panel drawn by nobody.
  def panel(*script)
    drawn = []
    RetrodexControls.stub(:draw_panel, ->(_, rows, small, hint) { drawn << [rows, small, hint] }) do
      script.each do |hands|
        Graphics.script = [hands]
        Graphics.update
        Input.update
        yield if block_given?
      end
    end
    drawn
  end

  def lit
    RetrodexKeysPanel.instance_variable_get(:@rows).select { |row| row[1].visible }.map(&:first)
  end

  def test_f1_on_a_computer_is_a_panel_over_the_game_that_goes_on
    RetrodexSpeed.free = true
    seen = []
    drawn = panel([], [:F1], [:F1], [], [:Z], []) { seen |= Input.held }
    assert_equal :full, RetrodexKeysPanel.mode
    assert_includes seen, :Z, 'the game gets the keys'
    assert_equal 106, Graphics.frame_count, 'the game was never stopped'
    assert_equal [[false, 'F1: smaller']], drawn.map { |d| d[1, 2] }
    assert_equal [:speed, 'Speed 1x, 2x, 3x'], drawn[0][0].last
    assert_equal [[true, 'F1: close']], panel([:F1], []).map { |d| d[1, 2] }
    panel([:F1], [])
    assert_nil RetrodexKeysPanel.mode
    panel([:F1], [])
    assert_equal :full, RetrodexKeysPanel.mode
  end

  def test_the_row_of_a_key_lights_up
    panel([:F1], [])
    panel([Input::C], [Input::C])
    assert_equal ['A'], lit
    panel([Input::LEFT, Input::B], [Input::LEFT, Input::B])
    assert_equal [:dpad, 'B'], lit
    panel([], [])
    assert_empty lit
  end

  def test_the_filter_has_a_row_of_its_own_with_a_keyboard
    RetrodexFilter.available = true
    RetrodexFilter.name = 'none'
    assert_equal [:filter, 'Picture filter'], panel([:F1], [])[0][0].last
    panel([:F3], [:F3])
    assert_equal [:filter], lit
    RetrodexFilter.name = 'crt'
    assert_equal 1, panel([], []).size, 'drawn again with the new one'
    RetrodexControls.stub(:keyboard?, false) { refute_includes panel([])[0][0].map(&:first), :filter }
  end

  def test_a_click_on_the_row_of_the_full_screen_does_that
    RetrodexFullScreen.available = true
    rows = panel([:F1], [])[0][0]
    assert_equal [:full, 'Full screen'], rows.last
    panel([:F11], [:F11])
    assert_equal [:full], lit
    2.times do |small|
      step = RetrodexControls.panel_step(rows.length, small == 1)
      top = 8 + RetrodexControls::PANEL_TOP[small == 1]
      Input.mouse_x = 900
      Input.mouse_y = (top + step * (rows.length - 1) + 5) * 2
      panel([], [Input::MOUSELEFT], [Input::MOUSELEFT], [])
      assert_equal small + 1, RetrodexFullScreen.turns
      assert_equal %i[full small][small], RetrodexKeysPanel.mode, 'the panel stays'
      Input.mouse_y -= step * 2
      panel([], [Input::MOUSELEFT], [], [])
      assert_equal small + 1, RetrodexFullScreen.turns
      assert_equal %i[small none][small], RetrodexKeysPanel.mode || :none, 'elsewhere it is an F1'
    end
    RetrodexControls.stub(:keyboard?, false) { refute_includes panel([:F1], [])[0][0].map(&:first), :full }
  end

  def test_the_full_screen_works_with_the_page_open_too
    on_a_phone { play([:F1], [], [], [:C], [], []) }
    assert_operator RetrodexFullScreen.frames, :>, 2
  end

  def test_the_pictures_a_game_takes_do_not_have_it
    panel([:F1], [])
    assert_equal [false], Graphics.snap_to_bitmap
    assert_equal [true], Sprite::LIVE.grep(Viewport).map(&:visible)
  end

  def test_a_game_that_starts_again_throws_it_away_and_it_comes_back
    panel([:F1], [])
    Sprite::LIVE.clear
    assert_equal 1, panel([]).size
    refute RetrodexKeysPanel.off?
  end

  def test_the_reminder_goes_away_and_comes_back_with_the_mouse
    clock = 50.0
    RetrodexKeysPanel.stub(:now, -> { clock }) do
      panel([], [])
      refute_empty Sprite::LIVE
      clock += 7
      panel([], [])
      assert_empty Sprite::LIVE
      Input.mouse_x = 30
      panel([], [])
      refute_empty Sprite::LIVE
      # 164x30 in the corner, twice as big.
      Input.mouse_x = 900
      Input.mouse_y = 40
      panel([], [Input::MOUSELEFT], [Input::MOUSELEFT], [])
      assert_equal :full, RetrodexKeysPanel.mode
      Input.mouse_x = 100
      panel([Input::MOUSELEFT], [])
      assert_equal :full, RetrodexKeysPanel.mode, 'elsewhere the click is only the game\'s'
    end
  end

  def test_with_a_controller_there_is_no_small_one
    RetrodexControls.stub(:keyboard?, false) do
      RetrodexSpeed.free = true
      drawn = panel([:F1], [])
      assert_equal 'F1: close', drawn[0][2]
      refute_includes drawn[0][0].map(&:first), :speed
      panel([:F1], [])
      assert_nil RetrodexKeysPanel.mode
    end
  end

  # As in Rejuvenation: hidden when the CyberNav opens, shown again when it closes.
  def test_a_game_that_shows_every_viewport_again_leaves_out_one_that_is_gone
    gone = lambda do |view|
      view.rect = view.rect
      false
    rescue StandardError
      true
    end
    view = RetrodexKeysPage.make(Viewport, 0, 0, 10, 10)
    refute gone.call(view)
    assert_equal :engine, view.rect, 'the game did not move it'
    RetrodexKeysPage.set(view, :dispose)
    assert gone.call(view)
  end

  # Essentials' Sprite_Resizer, when a game starts: any other error closes the game.
  def test_a_gone_viewport_says_so_with_the_error_of_the_engine
    view = RetrodexKeysPage.make(Viewport, 0, 0, 10, 10)
    RetrodexKeysPage.set(view, :dispose)
    assert_raises(RGSSError) { view.rect = view.rect }
  end

  # As in This Gym of Mine, which closed at its first menu with the panel open: the
  # game's own Sprite keeps its place in variables that a picture of ours never had.
  def test_a_game_that_moves_every_picture_again_leaves_ours_where_it_is
    picture = RetrodexKeysPage.make(Sprite)
    RetrodexKeysPage.set(picture, :x=, 30)
    theirs = Module.new do
      def x = @their_x
      def x=(value)
        raise TypeError, "Argument 0: Expected fixnum" unless value.is_a?(Integer)
        @their_x = value
      end
    end
    Sprite.prepend(theirs)
    picture.x = picture.x
    assert_equal 30, picture.x
  ensure
    theirs&.instance_methods(false)&.each { |name| theirs.send(:remove_method, name) }
  end

  def test_if_the_panel_fails_f1_opens_the_page
    RetrodexKeysPanel.instance_variable_set(:@off, true)
    play([:F1], [:F1], [], [], [:C], [], [])
    assert_equal 1, @drawn.size
  end

  def test_the_window_says_which_key
    assert_match(/\AOpalo .*F1: controls\z/, System.window_title)
    System.window_title = System.window_title
    assert_equal 1, System.window_title.scan('F1').size
  end

  # The engine keeps only the address of the text, and reads it later.
  def test_the_title_lives_until_the_engine_has_read_it
    title = System.window_title.dup
    id = [1].map { System.window_title = +'A title long enough not to be inside the object'; System.window_title.object_id }.first
    System.instance_variable_set(:@window_title, nil)
    10.times { Array.new(20_000) { +'x' * 60 }; GC.start }
    assert(ObjectSpace.each_object(String).any? { |s| s.object_id == id }, 'freed')
    System.window_title = title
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
    (tables + [RetrodexKeysPage::FIRST, RetrodexKeysPage::TITLE, RetrodexKeysPage::SPEED, RetrodexKeysPanel::NEXT, RetrodexControls::PC_COLUMNS, RetrodexControls::PC_LONG]).each do |t|
      assert_equal %w[it en es fr], t.keys
    end
    assert_equal [%i[pc pad android ios]], RetrodexKeysPage::FIRST.values.map(&:keys).uniq
  end
end

# Tests the retrodex-speed section of the preload: RPG Maker games at 2x and 3x.
# A small engine with its own clock: drawing waits for the next frame, as the
# real one does, and the game's code takes the time that the test says.
# Run: ruby modules/retrodex-engine/test/retrodex_speed_test.rb
require 'minitest/autorun'

$clock = 1000.0
$drawing = 0.002
$retrodex_frames_without_input = 0

module Graphics
  class << self
    attr_accessor :frame_rate, :frame_count, :drawn, :waited, :next_frame

    def update
      @started = $clock
      $clock += $drawing
      $clock = next_frame if next_frame > $clock
      self.next_frame = [$clock, next_frame].max + 1.0 / frame_rate
      self.frame_count += 1
      self.drawn += 1
    end

    def delta = $clock - @started.to_f
    def transition(duration = 8, *) = self.waited = duration
    def wait(duration) = self.waited = duration
  end
end

module System
  class << self
    def uptime = $clock
    def delta = $clock
    def puts(text) = (raise text if text =~ /not ready/)
  end
end

module Input
  LEFT = 4
  class << self
    attr_accessor :down, :fresh, :count, :text_input
    def update = nil
    def press?(b) = down.include?(b)
    def trigger?(b) = fresh.include?(b)
    def repeat?(_) = :engine
    def pressex?(b) = down.include?(b)
  end
end
RETRODEX_NATIVE_PRESS = Input.method(:press?)
# What most games' sections do before the speed is ready: X answers to L too.
module Buttons
  %i[trigger? press? repeat?].each do |m|
    define_method(m) { |b, *rest| b == 12 ? super(b, *rest) || super(11, *rest) : super(b, *rest) }
  end
end
Input.singleton_class.prepend(Buttons)

module RetrodexXeno
  ROWS = { 'en' => [['L', 'Use the registered item']] }
  def self.game? = $game == :xeno
end
module RetrodexFireAsh
  ROWS = { 'en' => [['Y', 'Game speed (1x, 2x, 3x)']] }
  def self.game? = $game == :fireash
end
module RetrodexKeysPage
  KEY = Input.method(:pressex?)
  def self.games = [RetrodexXeno, RetrodexFireAsh]
end

SOURCE = File.read(File.expand_path('../android/src/main/assets/retrodex/win32_wrap.rb', __dir__), encoding: 'UTF-8')
SECTION = SOURCE[/# >>> retrodex-speed.*?# <<< retrodex-speed/m] or abort 'section not found'
eval(SECTION) # rubocop:disable all
def RetrodexSpeed.now = $clock
$game = :fireash
RetrodexSpeed.run
abort 'a game with its own speed was changed' if RetrodexSpeed.const_defined?(:REPEAT)
$game = :xeno
RetrodexSpeed.run

class SpeedTest < Minitest::Test
  def setup
    $game = :xeno
    $drawing = 0.002
    $RETRODEX_DESKTOP = false
    $RGSS_SCRIPTS = []
    Input.down = []
    Input.fresh = []
    Input.text_input = false
    Graphics.frame_rate = 40
    Graphics.frame_count = 0
    Graphics.drawn = 0
    Graphics.next_frame = $clock
    %i[@available @asked @f @typed].each { |v| RetrodexSpeed.instance_variable_set(v, nil) }
    RetrodexSpeed.speed = 1
    RetrodexSpeed.instance_variable_set(:@available, nil)
  end

  # The game runs for some seconds; its code takes "work" seconds a frame.
  # Returns how fast frames, clock and pictures went.
  def play(seconds, work: 0.002)
    from = [$clock, Graphics.frame_count, System.uptime, Graphics.drawn]
    while $clock < from[0] + seconds
      Graphics.update
      yield if block_given?
      Input.update
      $clock += work
    end
    time = $clock - from[0]
    [(Graphics.frame_count - from[1]) / time / Graphics.frame_rate, (System.uptime - from[2]) / time, (Graphics.drawn - from[3]) / time]
  end

  def test_normal_until_asked
    frames, clock, drawn = play(5)
    assert_in_delta 1, frames, 0.02
    assert_in_delta 1, clock, 0.0001
    assert_in_delta 40, drawn, 1
    assert_equal :engine, Input.repeat?(4)
  end

  def test_frames_and_clocks_go_together_and_the_engine_draws_as_before
    [2, 3].each do |n|
      [40, 60].each do |rate|
        Graphics.frame_rate = rate
        RetrodexSpeed.speed = n
        frames, clock, drawn = play(5)
        assert_in_delta n, frames, 0.05
        assert_in_delta n, clock, 0.05
        assert_in_delta rate, drawn, 1
      end
    end
  end

  def test_the_clock_never_goes_back
    last = 0
    [1, 3, 2, 1, 3].each do |n|
      RetrodexSpeed.speed = n
      play(0.5) do
        assert_operator System.uptime, :>=, last
        last = System.uptime
      end
    end
  end

  def test_the_time_of_a_frame
    RetrodexSpeed.speed = 3
    sum = 0
    from = $clock
    play(2) { sum += Graphics.delta }
    assert_in_delta 3, sum / ($clock - from), 0.3
  end

  def test_a_slow_phone_still_shows_the_game
    RetrodexSpeed.speed = 3
    $drawing = 0.02
    frames, _, drawn = play(5, work: 0.03)
    assert_operator drawn, :>, 12
    assert_operator frames, :>, 0.6
  end

  def test_one_tap_is_one_step_and_a_held_arrow_goes_as_at_1x
    RetrodexSpeed.speed = 3
    steps = 0
    first = true
    Input.down = [4]
    play(0.3) do
      Input.fresh = first ? [4] : []
      first = false
      steps += 1 if Input.repeat?(4)
    end
    assert_equal 1, steps
    play(1) { steps += 1 if Input.repeat?(4) }
    assert_includes 9..11, steps
    Input.down = []
    play(0.2) { refute Input.repeat?(4) }
  end

  # A module of the game's section, prepended to Input, passes on to the speed.
  def test_the_buttons_of_a_games_section_still_count
    assert_equal :engine, Input.repeat?(12)
    RetrodexSpeed.speed = 3
    refute Input.repeat?(12)
    Input.down = Input.fresh = [11]
    Graphics.update
    assert Input.repeat?(12), 'X answers to L too'
  end

  def test_the_effects_drawn_by_the_engine
    RetrodexSpeed.speed = 2
    Graphics.transition(20)
    assert_equal 10, Graphics.waited
    Graphics.transition(0)
    assert_equal 0, Graphics.waited
    Graphics.wait(1)
    assert_equal 1, Graphics.waited
  end

  def test_a_game_with_its_own_speed_keeps_that_one
    $game = :fireash
    RetrodexSpeed.step
    assert_equal 1, RetrodexSpeed.speed
    $game = nil
    RetrodexSpeed.instance_variable_set(:@available, nil)
    $RGSS_SCRIPTS = [[1, 'Turbo', '', '$GameSpeed = 0']]
    refute RetrodexSpeed.available?
    RetrodexSpeed.instance_variable_set(:@available, nil)
    $RGSS_SCRIPTS = [[1, 'Main', '', "caf\xe9"]]
    assert RetrodexSpeed.available?
  end

  def test_the_phones_button_says_the_speed_only_where_there_is_one
    first = lambda do |game|
      $game = game
      ENV.delete('RETRODEX_SPEED')
      RetrodexSpeed.instance_variable_set(:@available, nil)
      RetrodexSpeed.instance_variable_set(:@ticks, 0)
      Graphics.update
      ENV['RETRODEX_SPEED']
    end
    assert_nil first.call(:fireash)
    assert_equal '1x', first.call(:xeno)
    RetrodexSpeed.step
    assert_equal '2x', ENV['RETRODEX_SPEED']
  end

  def test_the_keys
    Input.down = [:SCROLLLOCK]
    3.times { Graphics.update }
    assert_equal 2, RetrodexSpeed.speed, 'once until released'
    Input.down = [:F]
    3.times { Graphics.update }
    assert_equal 2, RetrodexSpeed.speed, 'on a phone F is only a letter'
    $RETRODEX_DESKTOP = true
    Input.text_input = true
    2.times { Graphics.update }
    assert_equal 2, RetrodexSpeed.speed, 'a letter of a name'
    Input.text_input = false
    2.times { Graphics.update }
    assert_equal 2, RetrodexSpeed.speed, 'the same press, as the name ends'
    Input.down = []
    Graphics.update
    Input.down = [:F]
    2.times { Graphics.update }
    assert_equal 3, RetrodexSpeed.speed
  end

  # Old Essentials read the keys of a name themselves (This Gym of Mine).
  def test_a_letter_of_a_name_typed_the_old_way
    $RETRODEX_DESKTOP = true
    window = Class.new do
      attr_accessor :gone
      def disposed? = gone
    end
    Object.const_set(:Window_TextEntry_Keyboard, window)
    entry = window.new
    Input.down = [:F]
    2.times { Graphics.update }
    assert_equal 1, RetrodexSpeed.speed
    Input.down = []
    Graphics.update
    entry.gone = true
    Input.down = [:F]
    2.times { Graphics.update }
    assert_equal 2, RetrodexSpeed.speed, 'the name is done'
  ensure
    Object.send(:remove_const, :Window_TextEntry_Keyboard)
  end

  # Essentials 20 and 21: the game's own speed is a plugin, loaded after the
  # first frame in some games.
  def test_a_speed_plugin_found_late
    $game = nil
    ENV.delete('RETRODEX_SPEED')
    RetrodexSpeed.instance_variable_set(:@available, nil)
    RetrodexSpeed.instance_variable_set(:@ticks, 0)
    Graphics.update
    assert_equal '1x', ENV['RETRODEX_SPEED']
    $GameSpeed = 0
    RetrodexSpeed.step
    assert_equal 1, RetrodexSpeed.speed
    assert_nil ENV['RETRODEX_SPEED']
    refute RetrodexSpeed.available?
  ensure
    $GameSpeed = nil
  end

  # The games known today. A new one is told apart by the words of its page.
  def test_which_games_have_their_own
    free = SOURCE.scan(/^module (Retrodex\w+)\n(.*?)^end$/m).filter_map do |name, code|
      rows = code[/^\tROWS = (\{.*?^\t\})/m, 1] or next
      name unless eval(rows)['en'].any? { |_, text| text =~ RetrodexSpeed::OWN_ROW } # rubocop:disable all
    end
    assert_equal %w[RetrodexXeno RetrodexTGOM RetrodexTGOMRankUp RetrodexUranium RetrodexSolar RetrodexOneShot], free
    assert_match RetrodexSpeed::OWN_ROW, 'Hold it: the game goes faster'
  end
end

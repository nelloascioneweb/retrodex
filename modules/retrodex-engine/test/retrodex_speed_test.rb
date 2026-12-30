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
    attr_accessor :frame_rate, :frame_count, :drawn, :waited, :next_frame, :frozen

    def update
      return if frozen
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
    %i[@available @asked @heard @before @f @typed @game].each { |v| RetrodexSpeed.instance_variable_set(v, nil) }
    RetrodexSpeed.speed = 1
    RetrodexSpeed.instance_variable_set(:@available, nil)
    $GameSpeed = $CanToggle = $speed_up = $game_switches = nil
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

  # The chip still draws when the next frame begins, which waits for it.
  def test_a_phone_with_a_slow_graphics_chip
    usual, = play(5, work: 0.1)
    RetrodexSpeed.speed = 2
    from = [$clock, Graphics.frame_count]
    while $clock < from[0] + 5
      drawn = Graphics.drawn
      Graphics.update
      $clock += Graphics.drawn > drawn ? 0.1 : 0.01
    end
    frames = (Graphics.frame_count - from[1]) / ($clock - from[0]) / Graphics.frame_rate
    assert_in_delta 2, frames / usual, 0.3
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

  def in_game(game)
    $game = game
    %i[@available @game @before].each { |v| RetrodexSpeed.instance_variable_set(v, nil) }
  end

  # Fire Ash: $GameSpeed is the speed itself, and a file keeps it.
  def test_the_games_own_speed_works_at_1x_and_never_multiplies_ours
    in_game(:fireash)
    kept = nil
    Object.send(:define_method, :save_speed_setting) { |n| kept = n }
    Object.send(:private, :save_speed_setting)
    $GameSpeed = 3
    Graphics.update
    assert_equal 3, $GameSpeed, 'its own, as before'
    RetrodexSpeed.step
    Graphics.update
    assert_equal [2, 1, 1], [RetrodexSpeed.speed, $GameSpeed, kept]
    $GameSpeed = 2 # its key again
    Graphics.update
    assert_equal 1, $GameSpeed
    2.times { RetrodexSpeed.step }
    $GameSpeed = 2
    Graphics.update
    assert_equal [1, 2], [RetrodexSpeed.speed, $GameSpeed]
  ensure
    Object.send(:remove_method, :save_speed_setting)
  end

  # Pokemon Z at its own 2x: the game skips Graphics.update when the touch comes.
  def test_a_short_touch_while_the_game_skips_a_frame
    Input.down = [:SCROLLLOCK]
    Input.update
    Input.down = []
    Input.update
    Graphics.update
    assert_equal 2, RetrodexSpeed.speed
    Graphics.update
    assert_equal 2, RetrodexSpeed.speed
  end

  # Anil and others: a place among the stages, which multiplies the clock.
  def test_a_game_that_multiplies_the_clock
    in_game(nil)
    Object.const_set(:SPEEDUP_STAGES, [1, 1.5, 2])
    $GameSpeed = 2
    clock = System.singleton_class
    clock.alias_method(:unscaled, :uptime)
    clock.define_method(:uptime) { SPEEDUP_STAGES[$GameSpeed] * unscaled }
    before = System.uptime
    RetrodexSpeed.step
    Graphics.update
    assert_equal 0, $GameSpeed
    # Never back in time, apart from the rounding of the numbers.
    assert_operator System.uptime, :>=, before - 1e-6
    _, speed, = play(3)
    assert_in_delta 2, speed, 0.05
  ensure
    clock.alias_method(:uptime, :unscaled)
    Object.send(:remove_const, :SPEEDUP_STAGES)
  end

  def test_the_games_that_change_the_frame_rate
    { 'RetrodexOpalo' => 100, 'RetrodexSevii' => 200, 'RetrodexAfricanvs' => 120, 'RetrodexDesolation' => 200, 'RetrodexReborn' => 120, 'RetrodexRejuv' => 120 }.each do |name, fast|
      in_game(nil)
      RetrodexSpeed.speed = 1
      RetrodexSpeed.instance_variable_set(:@game, name)
      Graphics.frame_rate = fast
      $speed_up = true
      Graphics.update
      assert_equal fast, Graphics.frame_rate, name
      RetrodexSpeed.speed = 3
      Graphics.update
      assert_equal 40, Graphics.frame_rate, name
      refute $speed_up, name if name =~ /Reborn|Rejuv|Desolation/
    end
  end

  # Africanvs plays at 40, or at 60 once its own key was used: neither is changed.
  def test_africanvs_goes_back_to_the_rate_it_had
    [40, 60].each do |usual|
      in_game(nil)
      RetrodexSpeed.speed = 1
      RetrodexSpeed.instance_variable_set(:@game, 'RetrodexAfricanvs')
      Graphics.frame_rate = usual
      Graphics.update
      Graphics.frame_rate = 120
      Graphics.update
      RetrodexSpeed.speed = 2
      Graphics.update
      assert_equal usual, Graphics.frame_rate
    end
  end

  def test_insurgence_keeps_its_speed_in_the_save
    in_game(nil)
    RetrodexSpeed.instance_variable_set(:@game, 'RetrodexInsurgence')
    $PokemonSystem = Struct.new(:turbospeed).new(3)
    Graphics.frame_rate = 220
    RetrodexSpeed.speed = 2
    Graphics.update
    assert_equal [0, 40], [$PokemonSystem.turbospeed, Graphics.frame_rate]
  ensure
    $PokemonSystem = nil
  end

  def test_it_waits_where_the_game_forbids_its_own
    in_game(nil)
    RetrodexSpeed.instance_variable_set(:@game, 'RetrodexUT')
    RetrodexSpeed.speed = 3
    $game_switches = { 996 => true }
    frames, clock, = play(3)
    assert_in_delta 1, frames, 0.05
    assert_in_delta 1, clock, 0.05
    assert_equal '1x', ENV['RETRODEX_SPEED']
    $game_switches = {}
    frames, = play(3)
    assert_in_delta 3, frames, 0.1
    assert_equal '3x', ENV['RETRODEX_SPEED']
  end

  # Anil: the engine does not wait there, thousands of frames a second.
  def test_the_clock_on_a_frozen_screen
    RetrodexSpeed.speed = 3
    Graphics.frozen = true
    _, clock, = play(3, work: 0.0001)
    assert_operator clock, :<=, 3.05
  ensure
    Graphics.frozen = nil
  end

  def test_an_unknown_game
    { '$GameSpeed = 0; SPEEDUP_STAGES = [1, 2]' => true, 'SPEEDUP_STAGES = [1, 2]' => false, "caf\xe9" => true }.each do |code, there|
      in_game(nil)
      $RGSS_SCRIPTS = [[1, 'Turbo', '', code]]
      assert_equal there, RetrodexSpeed.available?, code
    end
  end

  def test_the_phones_button_says_the_speed
    %i[fireash xeno].each do |game|
      in_game(game)
      RetrodexSpeed.speed = 1
      ENV.delete('RETRODEX_SPEED')
      RetrodexSpeed.instance_variable_set(:@ticks, 0)
      Graphics.update
      assert_equal '1x', ENV['RETRODEX_SPEED']
      RetrodexSpeed.step
      assert_equal '2x', ENV['RETRODEX_SPEED']
    end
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

  def test_on_a_computer_f_is_only_the_speed
    Input.down = [0x46, :F, 0x74]
    assert Input.pressex?(0x46), 'on a phone nothing changes'
    $RETRODEX_DESKTOP = true
    refute Input.pressex?(0x46)
    refute Input.pressex?(:F)
    assert Input.pressex?(0x74)
    Graphics.update
    assert_equal 2, RetrodexSpeed.speed
    Input.text_input = true
    assert Input.pressex?(:F), 'a letter of a name'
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
  # first frame in some games. Not the usual one: ours leaves.
  def test_a_speed_plugin_found_late
    in_game(nil)
    ENV.delete('RETRODEX_SPEED')
    RetrodexSpeed.instance_variable_set(:@available, nil)
    RetrodexSpeed.instance_variable_set(:@ticks, 0)
    Graphics.update
    assert_equal '1x', ENV['RETRODEX_SPEED']
    $CanToggle = true
    RetrodexSpeed.step
    assert_equal 1, RetrodexSpeed.speed
    assert_nil ENV['RETRODEX_SPEED']
    refute RetrodexSpeed.available?
  end

  # The tables name sections that exist.
  def test_the_names_of_the_games
    (RetrodexSpeed::CALM.keys + RetrodexSpeed::WAITS.keys).each { |name| assert_match(/^module #{name}$/, SOURCE) }
  end
end

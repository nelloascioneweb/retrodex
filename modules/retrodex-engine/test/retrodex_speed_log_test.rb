# Tests for the speed line in the log (win32_wrap.rb, section retrodex-speed-log).
# Run: ruby modules/retrodex-engine/test/retrodex_speed_log_test.rb
require "minitest/autorun"
require "minitest/mock"

module System
  LOG = []
  def self.puts(s) LOG << s.to_s end
end
module Graphics
  def self.frame_rate; 40; end
  def self.update; :done; end
end

module RetrodexSpeed
  class << self
    attr_accessor :speed
  end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-speed-log.*?^# <<< retrodex-speed-log$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)
RetrodexSpeedLog.run

class RetrodexSpeedLogTest < Minitest::Test
  def setup
    System::LOG.clear
    RetrodexSpeed.speed = 1
    RetrodexSpeedLog.instance_eval { @last = nil; @times = Hash.new(0); @parts = {}; @frames = @late = @late_gc = 0; @time = @scripts = @longest = @longest_gc = 0.0 }
  end

  # seconds of play at that speed, with that time in the scripts.
  def play(seconds, fps, scripts, from = 100.0)
    (seconds * fps).to_i.times { |i| t = from + i / fps.to_f; RetrodexSpeedLog.frame(t + scripts - 1.0 / fps, t) }
  end

  def test_slow_game_is_noted
    play(61, 20, 0.03)
    assert_equal ["[Retrodex] slow: 20 of 40 frames per second, scripts 30.0 ms a frame"], System::LOG
  end

  def test_good_speed_says_nothing
    play(200, 40, 0.01)
    assert_empty System::LOG
  end

  def test_only_at_1x
    RetrodexSpeed.speed = 3
    play(61, 20, 0.03)
    assert_empty System::LOG
  end

  def test_at_most_once_a_minute
    play(185, 20, 0.03)
    assert_equal 3, System::LOG.size
  end

  def test_time_away_does_not_count
    play(50, 40, 0.01)
    play(50, 40, 0.01, 5000.0)
    assert_empty System::LOG
  end

  # A minute at full speed with a jerk every ten seconds, half of them while
  # Ruby freed memory.
  def test_jerks_at_full_speed_are_noted
    gc = 0.0
    RetrodexSpeedLog.stub(:gc_time, -> { gc }) do
      t = 100.0
      2500.times do |i|
        t += i % 400 == 399 ? 0.12 : 0.025
        gc += 0.08 if i % 800 == 799
        RetrodexSpeedLog.frame(t - 0.01, t)
      end
    end
    assert_equal ["[Retrodex] late frames: 5 in a minute, the longest 120 ms; 2 while Ruby freed memory, to 80 ms"], System::LOG
  end

  def test_walking_is_noted_after_a_few_steps
    RetrodexSpeedLog.stub(:doing, :walking) do
      play(30, 30, 0.03)
    end
    assert_equal ["[Retrodex] walking: 30 of 40 frames per second, scripts 30.0 ms a frame (most 30, engine 3); 0 of 300 late, 0 by the scripts"] * 2, System::LOG
  end

  def test_a_battle_is_noted
    RetrodexSpeedLog.stub(:doing, :battle) do
      play(30, 40, 0.01)
    end
    assert_equal ["[Retrodex] battle: 40 of 40 frames per second, scripts 10.0 ms a frame (most 10, engine 15); 0 of 600 late, 0 by the scripts"], System::LOG
  end

  class ::Scene_Map; end
  class ::PokeBattle_Battle
    def pbStartBattle(lose = false) = [lose, RetrodexSpeedLog.doing]
  end

  def test_knows_a_battle_from_the_map
    $scene = Scene_Map.new
    $game_player = Struct.new(:moving?).new(true)
    assert_equal :walking, RetrodexSpeedLog.doing
    assert_equal [true, :battle], PokeBattle_Battle.new.pbStartBattle(true)
    assert_equal :walking, RetrodexSpeedLog.doing
  ensure
    $scene = $game_player = nil
  end

  def test_update_still_answers_when_the_game_wraps_it
    class << Graphics
      alias_method :game_update, :update
      def update; game_update; end
    end
    assert_equal :done, Graphics.update
  end
end

# Tests for the speed line in the log (win32_wrap.rb, section retrodex-speed-log).
# Run: ruby modules/retrodex-engine/test/retrodex_speed_log_test.rb
require "minitest/autorun"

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
    RetrodexSpeedLog.instance_eval { @last = nil; @frames = 0; @time = @scripts = 0.0 }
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

  def test_update_still_answers_when_the_game_wraps_it
    class << Graphics
      alias_method :game_update, :update
      def update; game_update; end
    end
    assert_equal :done, Graphics.update
  end
end

# Tests for the pictures that stand still (win32_wrap.rb, section retrodex-stalls).
# Run: ruby modules/retrodex-engine/test/retrodex_stalls_test.rb
require "minitest/autorun"

module System
  LOG = []
  def self.puts(s) LOG << s.to_s end
end
module Graphics
  def self.update; :done; end
end
PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-stalls.*?^# <<< retrodex-stalls$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)
RetrodexStalls.run

class RetrodexStallsTest < Minitest::Test
  def setup
    System::LOG.clear
    RetrodexStalls.instance_eval { @lines = 0; @last = @seen = nil }
    5.times { Graphics.update; sleep 0.01 }
  end

  def heavy_picture(seconds)
    till = RetrodexStalls.now + seconds
    1000.times.map { |i| Math.sqrt(i) } while RetrodexStalls.now < till
  end

  def test_names_the_method_that_kept_the_picture_still
    heavy_picture(0.7)
    assert_equal :done, Graphics.update
    assert_equal 1, System::LOG.size
    assert_match(/picture still for 0\.[67] s: .*heavy_picture/, System::LOG[0])
  end

  # GS Vitro and This Gym of Mine write Array#first again, without a number.
  def test_names_it_also_where_the_game_has_its_own_first
    Array.class_eval do
      alias_method :first_of_ruby, :first
      def first(*) = self[0]
    end
    heavy_picture(0.7)
    Graphics.update
    Array.class_eval { alias_method :first, :first_of_ruby }
    assert_match(/heavy_picture/, System::LOG[0].to_s)
  end

  def test_play_as_usual_says_nothing
    20.times { heavy_picture(0.02); Graphics.update }
    assert_empty System::LOG
  end

  # Before an online request (retrodex-offline).
  def test_its_thread_ends_and_starts_again
    ours = RetrodexStalls.instance_variable_get(:@watcher)
    assert_predicate ours, :alive?
    RetrodexStalls.rest
    refute_predicate ours, :alive?
    RetrodexStalls.rest
    Graphics.update
    heavy_picture(0.7)
    Graphics.update
    assert_match(/heavy_picture/, System::LOG[0].to_s)
  end

  def test_not_without_end
    RetrodexStalls.instance_eval { @lines = 11 }
    2.times { heavy_picture(0.4); Graphics.update }
    assert_equal 1, System::LOG.size
  end
end

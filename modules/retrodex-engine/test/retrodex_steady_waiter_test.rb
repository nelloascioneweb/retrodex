# Tests for the pace of Elite Battle: DX's animations (win32_wrap.rb, section
# retrodex-steady-waiter), on a clock of their own.
# Run: ruby modules/retrodex-engine/test/retrodex_steady_waiter_test.rb
require "minitest/autorun"

module System
  class << self
    attr_accessor :uptime
  end
end
# A picture lasts a sixtieth of a second.
module Graphics
  class << self
    attr_accessor :frame_count, :at
    def update
      System.uptime += 1 / 60.0
      self.frame_count += 1
      at << System.uptime
    end
  end
end
module Input
  class << self
    attr_accessor :count
    def update; self.count += 1; end
  end
end
def pbUpdateSceneMap; $maps += 1; end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-steady-waiter.*?^# <<< retrodex-steady-waiter$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)

# A pacing class that works as the plugin's does, written for this test.
WAITER = <<~'RUBY'
  class EbdxWaiter
    def initialize
      @each_duration = 0.025
      @timer_end = System.uptime
    end

    def wait(frames = 1, accept_input = true, intro_anim = true)
      @timer_end += frames * @each_duration
      until System.uptime >= @timer_end
        Graphics.update
        Input.update if accept_input
        pbUpdateSceneMap if intro_anim
      end
    end

    def graphics_update(frames = 1)
      @timer_end += frames * @each_duration
      Graphics.update until System.uptime >= @timer_end
    end
  end
RUBY
module Before; end
module After; end
Before.module_eval(WAITER)
FIXED = RetrodexSteadyWaiter.fix(WAITER)
After.module_eval(FIXED)

class RetrodexSteadyWaiterTest < Minitest::Test
  # Steps that need `cost` seconds each: [time of each picture and of the end, whole time].
  def play(where, costs, method = :wait, *args)
    System.uptime = 10.0
    Graphics.frame_count = Input.count = $maps = 0
    Graphics.at = [10.0]
    waiter = where::EbdxWaiter.new
    costs.each do |cost|
      System.uptime += cost
      waiter.send(method, *args)
    end
    [Graphics.at + [System.uptime], System.uptime - 10.0]
  end

  def longest(pictures) pictures.each_cons(2).map { |a, b| b - a }.max end

  def test_same_lines_and_only_once
    assert_equal WAITER.lines.size, FIXED.lines.size
    assert_nil RetrodexSteadyWaiter.fix(FIXED)
    assert_nil RetrodexSteadyWaiter.fix("class Other\nend\n")
    assert_includes RetrodexSteadyWaiter.fix(WAITER.gsub("\n", "\r\n")), "prepend RetrodexSteadyWaiter\r\n"
  end

  def test_a_fast_device_draws_exactly_as_before
    [0.0, 0.004, 0.008].each do |cost|
      [[:wait], [:wait, 1, true, false], [:wait, 4], [:graphics_update, 2]].each do |how|
        assert_equal play(Before, [cost] * 200, *how), play(After, [cost] * 200, *how)
      end
    end
  end

  def test_a_slow_device_no_longer_stands_still
    before, = play(Before, [0.035] * 100)
    assert_equal 2, before.size, "the plugin's own way never draws"
    after, = play(After, [0.035] * 100)
    assert_operator longest(after), :<, 0.13
    assert_operator after.size, :>, 40
  end

  def test_after_a_load_it_does_not_rush
    costs = [0.005] * 10 + [1.5] + [0.005] * 60
    before, = play(Before, costs)
    after, = play(After, costs)
    assert_operator longest(before), :>, 1.7
    assert_operator longest(after), :<, 1.53
  end

  def test_keys_and_map_follow_as_asked
    play(After, [0.06] * 20, :wait, 1, false, false)
    assert_equal [0, 0], [Input.count, $maps]
    play(After, [0.06] * 20, :wait, 1, true, true)
    assert_operator Input.count, :>=, 18
    assert_equal Input.count, $maps
  end
end

# Tests for a game that stops for good (win32_wrap.rb, section retrodex-stuck).
# Run: ruby modules/retrodex-engine/test/retrodex_stuck_test.rb
require "minitest/autorun"

module System
  LOG = []
  def self.puts(s) LOG << s.to_s end
end
module Graphics
  def self.update(*a); a.empty? ? :done : a; end
end
PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-stuck.*?^# <<< retrodex-stuck$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)
STDOUT.sync = false
RetrodexStuck.run
SYNC = STDOUT.sync

class RetrodexStuckTest < Minitest::Test
  def setup
    System::LOG.clear
  end

  # A game whose main thread does what the block says; a "second" is 10 ms.
  def play(&block)
    main = Thread.new(&block)
    watcher = RetrodexStuck.watch(main, 0.01)
    main.join(3)
    watcher.join(1)
    System::LOG
  end

  def waits_without_end(seconds)
    till = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    nil while Process.clock_gettime(Process::CLOCK_MONOTONIC) < till
  end

  def test_the_lines_of_the_game_go_out_at_once
    assert SYNC
  end

  def test_tells_where_a_stopped_game_is
    log = play { Graphics.update; waits_without_end(0.8) }
    assert_match(/\A\[Retrodex\] no new picture for 5 s, the game is at: .*waits_without_end/, log[0].to_s)
  end

  def test_a_game_that_draws_says_nothing
    assert_empty play { 80.times { Graphics.update; sleep 0.005 } }
  end

  def test_not_without_end
    log = play { 12.times { Graphics.update; sleep 0.15 } }
    assert_operator log.size, :<=, RetrodexStuck::LINES
    refute_empty log
  end

  # A phone puts the game to sleep in the background: only on a computer.
  def test_only_on_a_computer
    assert_equal ["RetrodexStuck.run if $RETRODEX_DESKTOP"], File.read(PRELOAD).lines.map(&:chomp).grep(/^\s*RetrodexStuck\.run/)
  end

  def test_the_picture_is_drawn_as_before
    assert_equal :done, Graphics.update
    assert_equal [1, 2], Graphics.update(1, 2)
  end
end

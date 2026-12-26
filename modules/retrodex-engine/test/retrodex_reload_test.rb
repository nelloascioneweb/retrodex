# Tests for the retrodex-reload section of the engine preload
# (modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb):
# on iPhone a second game runs in the same Ruby as the first one.
# Run: ruby modules/retrodex-engine/test/retrodex_reload_test.rb
require "minitest/autorun"

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
SECTION = File.read(PRELOAD)[/^# >>> retrodex-reload.*?^# <<< retrodex-reload$/m] or raise "retrodex-reload not found"

class RetrodexReloadTest < Minitest::Test
  # What the preload does to File.read (alias + wrapper, then a prepended hook).
  def first_game_hooks
    Object.const_set(:RdxGame, Module.new)
    RdxGame.const_set(:FileClassRead, Module.new { def read(p, *a, **k) super end })
    class << File
      alias_method :rdx_exact_read, :read
      define_method(:read) { |p, *a, **k, &b| rdx_exact_read(p, *a, **k, &b) }
    end
    File.singleton_class.prepend(RdxGame::FileClassRead)
  end

  # What engine patch 0105 does after the game: methods back, constants gone.
  def reset_after_game
    class << File
      remove_method :read
      remove_method :rdx_exact_read
    end
    Object.send(:remove_const, :RdxGame)
  end

  def test_second_game_reads_files
    first_game_hooks
    stale = File.singleton_class.ancestors.first
    reset_after_game
    eval(SECTION, TOPLEVEL_BINDING, PRELOAD)
    assert_empty stale.instance_methods(false)
    first_game_hooks # the second game installs the same hooks again
    assert_equal File.binread(__FILE__), File.read(__FILE__)
  ensure
    reset_after_game rescue nil
  end

  # A variable watched by the first game is not watched in the second one.
  def test_watchers_of_the_first_game_are_gone
    seen = []
    trace_var(:$rdx_watched, proc { |v| seen << v })
    $rdx_watched = 1
    eval(SECTION, TOPLEVEL_BINDING, PRELOAD)
    $rdx_watched = 2
    assert_equal [1], seen
  ensure
    untrace_var(:$rdx_watched)
  end

  def test_live_modules_are_kept
    m = Module.new { def rdx_live; 1 end }
    Object.const_set(:RdxLive, m)
    String.prepend(RdxLive)
    eval(SECTION, TOPLEVEL_BINDING, PRELOAD)
    assert_equal 1, "x".rdx_live
  ensure
    Object.send(:remove_const, :RdxLive) rescue nil
  end
end

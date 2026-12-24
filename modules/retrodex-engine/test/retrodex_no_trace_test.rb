# Tests for the retrodex-no-trace section of the engine preload
# (modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb):
# errors without a backtrace crashed the engine instead of showing a message.
# What the engine gets (no Ruby code running) can only be seen in the engine:
# here an empty "caller_locations" stands for it.
# Run: ruby modules/retrodex-engine/test/retrodex_no_trace_test.rb
require "minitest/autorun"

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
section = File.read(PRELOAD)[/^# >>> retrodex-no-trace.*?^# <<< retrodex-no-trace$/m] or raise "retrodex-no-trace section not found"
eval(section, TOPLEVEL_BINDING, PRELOAD)

class RetrodexNoTraceTest < Minitest::Test
  KINDS = [NoMemoryError, SystemStackError]

  def asked_by_the_engine(error, callers)
    error.define_singleton_method(:caller_locations) { |*| callers }
    error.backtrace
  end

  def test_the_engine_always_gets_a_line
    KINDS.each do |k|
      [[], nil].each { |c| assert_equal ["(unknown):0:in `(unknown)'"], asked_by_the_engine(k.new("x"), c) }
    end
  end

  def test_the_engine_gets_the_real_backtrace_when_there_is_one
    KINDS.each do |k|
      e = k.new("x")
      e.set_backtrace(["Main:12:in `run'"])
      assert_equal ["Main:12:in `run'"], asked_by_the_engine(e, [])
    end
  end

  def test_a_game_still_sees_no_backtrace
    KINDS.each { |k| assert_nil k.new("x").backtrace }
  end

  def test_raised_errors_keep_their_real_backtrace
    KINDS.each do |k|
      e = begin; raise k, "x"; rescue Exception => error; error; end
      assert_match(/retrodex_no_trace_test\.rb:\d+:in .*test_raised_errors/, e.backtrace.first)
      assert_equal "x", e.message
    end
  end

  def test_deep_recursion_is_rescued_as_before
    deep = ->(n) { deep.(n + 1) }
    e = assert_raises(SystemStackError) { deep.(0) }
    assert_match(/stack level too deep/, e.message)
    refute_equal "(unknown):0:in `(unknown)'", e.backtrace&.first
  end

  def test_other_errors_are_not_touched
    e = begin; nil.nothing; rescue NoMethodError => error; error; end
    assert_match(/retrodex_no_trace_test\.rb/, e.backtrace.first)
    refute_includes NoMethodError.ancestors, RetrodexNoTrace
    assert_nil RuntimeError.new("x").backtrace
  end
end

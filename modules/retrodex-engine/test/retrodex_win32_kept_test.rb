# Tests for the Win32API objects kept for the same function (win32_wrap.rb,
# section retrodex-win32-kept).
# Run: ruby modules/retrodex-engine/test/retrodex_win32_kept_test.rb
require "minitest/autorun"

module System
  LOG = []
  def self.puts(s) LOG << s.to_s end
end

# The preload's own stand-in, as it is away from Windows: an answer object of
# ours for the functions it knows, nothing for the others.
module Impl
  class GetCurrentThreadId
    def call(_args) = 1
  end
  class ShowCursor
    def initialize = @count = 0
    def call(args) = @count += args[0] == 1 ? 1 : -1
  end
end

class Win32API
  class << self
    attr_accessor :made
  end
  self.made = 0

  def initialize(dll, func, *args)
    Win32API.made += 1
    @dll, @func, @called = dll, func, false
    klass = Impl.const_get(func) if Impl.const_defined?(func)
    @mkxp_wrap_impl = klass.new if klass
  end

  def call(*args) = @mkxp_wrap_impl ? @mkxp_wrap_impl.call(args) : 0
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-win32-kept.*?^# <<< retrodex-win32-kept$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)

class RetrodexWin32KeptTest < Minitest::Test
  def setup
    RetrodexWin32Kept.kept.clear
    Win32API.made = 0
    System::LOG.clear
  end

  # pbSameThread at every key of every frame.
  def test_the_same_function_is_made_once
    a = Win32API.new('kernel32', 'GetCurrentThreadId', '%w()', 'l')
    100.times { assert Win32API.new('kernel32', 'GetCurrentThreadId', '%w()', 'l').equal?(a) }
    assert_equal 1, Win32API.made
    assert_equal 1, a.call
  end

  def test_other_arguments_get_their_own
    a = Win32API.new('kernel32', 'GetCurrentThreadId', '%w()', 'l')
    b = Win32API.new('kernel32', 'GetCurrentThreadId', %w[l], 'l')
    c = Win32API.new('KERNEL32', 'GetCurrentThreadId', '%w()', 'l')
    refute a.equal?(b)
    refute a.equal?(c)
    assert_equal 3, Win32API.made
  end

  # One that counts something of its own, and one we have no answer for.
  def test_what_keeps_something_is_made_each_time
    2.times { Win32API.new('user32', 'ShowCursor', 'l', 'l') }
    2.times { Win32API.new('user32', 'MessageBoxA', 'lppl', 'l') }
    assert_equal 4, Win32API.made
    assert_empty RetrodexWin32Kept.kept
  end

  def test_a_class_of_the_game_is_made_each_time
    mine = Class.new(Win32API)
    2.times { mine.new('kernel32', 'GetCurrentThreadId', '%w()', 'l') }
    assert_equal 2, Win32API.made
  end

  def test_odd_arguments_are_made_each_time
    2.times { Win32API.new('kernel32', 'GetCurrentThreadId', Object.new, 'l') }
    assert_equal 2, Win32API.made
  end

  def test_the_list_stays_small
    (RetrodexWin32Kept::LIMIT + 50).times { |i| Win32API.new('kernel32', 'GetCurrentThreadId', "x#{i}", 'l') }
    assert_operator RetrodexWin32Kept.kept.size, :<=, RetrodexWin32Kept::LIMIT
  end

  def test_installed_once
    RetrodexWin32Kept.run
    assert_equal 1, Win32API.singleton_class.ancestors.count(RetrodexWin32Kept::New)
    assert_empty System::LOG
  end
end

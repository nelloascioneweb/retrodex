# Tests for the retrodex-nil-self section of the engine preload
# (modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb):
# the engine runs game scripts with self = nil, so a method defined outside
# any class that writes an @variable stopped the game (Opalo's Fly).
# Run: ruby modules/retrodex-engine/test/retrodex_nil_self_test.rb
require "minitest/autorun"

module System; def self.puts(*) end; end
PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
section = File.read(PRELOAD)[/^# >>> retrodex-nil-self.*?^# <<< retrodex-nil-self$/m] or raise "retrodex-nil-self section not found"
eval(section.sub(/^RetrodexNilSelf\.run$/, ""), TOPLEVEL_BINDING, PRELOAD)

# Opalo's Fly animation (KleinStudio), cut down: the shape that failed.
FLY = <<~'RUBY'
  def pbFlyTest(landing=false)
    @initialy = 96
    @flybird ||= []
    @flybird << landing
    @flybird.size
  end

  def pbPlainTest(x)
    x * 2
  end

  class FlyHolderTest
    def own_method
      @mine = 1
    end
  end
RUBY

class RetrodexNilSelfTest < Minitest::Test
  def setup
    m = RetrodexNilSelf::MAIN
    m.instance_variables.each { |v| m.remove_instance_variable(v) }
  end

  # The engine evaluates each script at the top (methods land in Object),
  # with nil as self: their callers then call them on nil.
  def run_like_the_engine(src)
    scripts = [[1, "Vuelo", nil, src.dup]]
    $RGSS_SCRIPTS = scripts
    RetrodexNilSelf.run
    eval(scripts[0][3], TOPLEVEL_BINDING, "Vuelo")
    scripts[0][3]
  end

  def test_names_found
    assert_equal ["pbFlyTest"], RetrodexNilSelf.names(FLY)
    assert_equal [], RetrodexNilSelf.names("def a\n  @x == 1\nend\n")
    assert_equal ["b"], RetrodexNilSelf.names("def b\n  @x ||= 1\nend\n")
    assert_equal [], RetrodexNilSelf.names("class A\n  def c\n    @x = 1\n  end\nend\n")
  end

  def test_the_fly_animation_runs_on_nil
    src = run_like_the_engine(FLY)
    assert src.start_with?(FLY), "the game's lines keep their numbers"
    assert_equal 1, nil.send(:pbFlyTest)
    assert_equal 2, nil.send(:pbFlyTest, true)
    assert_equal 96, RetrodexNilSelf::MAIN.instance_variable_get(:@initialy)
  end

  def test_without_the_fix_it_fails_as_in_the_report
    eval("def pbBrokenTest; @a = 1; end", TOPLEVEL_BINDING, "x")
    e = assert_raises(FrozenError) { nil.send(:pbBrokenTest) }
    assert_match(/frozen NilClass/, e.message)
  end

  def test_a_real_object_keeps_its_own_variables
    run_like_the_engine(FLY)
    holder = Object.new
    holder.send(:pbFlyTest)
    assert_equal 96, holder.instance_variable_get(:@initialy)
  end

  def test_wrapping_twice_is_harmless
    run_like_the_engine(FLY)
    RetrodexNilSelf.wrap("pbFlyTest")
    assert_kind_of Integer, nil.send(:pbFlyTest)
  end

  def test_a_redefined_method_is_wrapped_again
    run_like_the_engine(FLY)
    run_like_the_engine("def pbFlyTest(*)\n  @again = true\nend\n")
    assert nil.send(:pbFlyTest)
    assert RetrodexNilSelf::MAIN.instance_variable_get(:@again)
  end

  def test_other_methods_and_classes_are_untouched
    run_like_the_engine(FLY)
    assert_equal 4, nil.send(:pbPlainTest, 2)
    assert_equal 1, FlyHolderTest.new.own_method
    refute Object.private_method_defined?(:retrodex_nil_self_pbPlainTest)
  end

  def test_question_marks_and_blocks
    run_like_the_engine("def pbAskTest?(&b)\n  @asked = b.call\nend\n")
    assert_equal 5, nil.send(:pbAskTest?) { 5 }
  end
end

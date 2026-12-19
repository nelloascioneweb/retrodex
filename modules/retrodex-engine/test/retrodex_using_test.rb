# Tests for the retrodex-using section of the engine preload
# (modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb):
# old Essentials' top-level using(window) { } helper called from a module
# method (Opalo's UIHelper.pbChooseNumber) instead of Module#using.
# Run: ruby modules/retrodex-engine/test/retrodex_using_test.rb
require "minitest/autorun"

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
section = File.read(PRELOAD)[/^# >>> retrodex-using.*?^# <<< retrodex-using$/m] or raise "retrodex-using section not found"
eval(section, TOPLEVEL_BINDING, PRELOAD)
RetrodexUsing.run

# As in Opalo's SpriteWindow script.
eval(<<~'RUBY', TOPLEVEL_BINDING)
  def using(window)
    begin
      yield if block_given?
    ensure
      $retrodex_disposed = window
    end
  end
  module UIHelper
    def self.pbChooseNumber
      ret = nil
      using(numwindow = "x000") { ret = numwindow.length }
      ret
    end
  end
  module RetrodexTestRefine
    refine(String) { def retrodex_shout; upcase; end }
  end
RUBY

class RetrodexUsingTest < Minitest::Test
  def test_module_method_reaches_the_game_helper
    assert_equal 4, UIHelper.pbChooseNumber
    assert_equal "x000", $retrodex_disposed
  end

  def test_instance_method_still_works
    obj = Object.new
    def obj.run; using("w") { 7 }; end
    assert_equal 7, obj.run
  end

  def test_refinements_still_work
    out = eval("using RetrodexTestRefine; 'a'.retrodex_shout", TOPLEVEL_BINDING)
    assert_equal "A", out
  end
end

# Test for the section retrodex-mouse-window of win32_wrap.rb.
# Run: ruby modules/retrodex-engine/test/retrodex_mouse_window_test.rb
require "minitest/autorun"

mouse_window_source = File.read(File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__))
eval(mouse_window_source[/^module RetrodexMouseWindow\n.*?^end\n/m] || raise("RetrodexMouseWindow not found"), TOPLEVEL_BINDING)

class RetrodexMouseWindowTest < Minitest::Test
  # The engine answers on Input, the game asks System.
  def test_the_old_name_answers_like_the_new_one
    input = Module.new { class << self; attr_accessor :mouse_in_window; end }
    system = Module.new
    RetrodexMouseWindow.install(system, input)
    [true, false].each do |inside|
      input.mouse_in_window = inside
      assert_equal [inside, inside], [system.mouse_in_window, system.mouse_in_window?]
    end
  end

  def test_an_engine_without_mouse_says_no
    system = Module.new
    RetrodexMouseWindow.install(system, Module.new)
    assert_equal false, system.mouse_in_window
  end

  def test_an_engine_that_has_the_name_keeps_its_own
    system = Module.new { def self.mouse_in_window = :own }
    RetrodexMouseWindow.install(system, Module.new)
    assert_equal :own, system.mouse_in_window
  end
end

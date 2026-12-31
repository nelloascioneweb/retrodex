# frozen_string_literal: false
# ruby modules/retrodex-engine/test/retrodex_old_names_test.rb
require 'minitest/autorun'
require 'zlib'
WRAP = File.read(ENV['WRAP'] || File.join(__dir__, '../android/src/main/assets/retrodex/win32_wrap.rb'), encoding: 'UTF-8').delete("\r")
eval(WRAP[/^module RetrodexOldNames\n.*?^end\n/m])

class OldNamesTest < Minitest::Test
  # The engine's class, as small as it can be.
  def engine(name, method)
    Object.send(:remove_const, name) if Object.const_defined?(name)
    Object.const_set(name, Class.new { define_method(method) { 'engine' } })
  end

  TEXT = "class Bitmap\n  alias mkxp_draw_text draw_text\n  def draw_text\n    'game ' + mkxp_draw_text\n  end\nend\n"

  def test_second_time_does_not_call_itself
    engine(:Bitmap, :draw_text)
    2.times { eval(TEXT, TOPLEVEL_BINDING) }
    assert_raises(SystemStackError) { Bitmap.new.draw_text }
    engine(:Bitmap, :draw_text)
    fixed = RetrodexOldNames.fix(TEXT)
    3.times { eval(fixed, TOPLEVEL_BINDING) }
    assert_equal 'game engine', Bitmap.new.draw_text
  end

  # Two scripts that keep a method under the same name: both the first time.
  def test_two_scripts_in_a_row
    engine(:Sprite, :update)
    one = "class Sprite\n  alias_method :one_update, :update\n  def update\n    '1' + one_update\n  end\nend\n"
    two = "class Sprite\n  alias :two_update :update # turbo\n  def update\n    '2' + two_update\n  end\nend\n"
    fixed = [one, two].map { |s| RetrodexOldNames.fix(s) }
    2.times { fixed.each { |s| eval(s, TOPLEVEL_BINDING) } }
    assert_equal '21engine', Sprite.new.update
  end

  def test_singletons_and_lines_kept
    src = "module Graphics\r\n  class << Graphics\r\n    alias fast_update update\r\n  end\r\n  def self.update\r\n    fast_update\r\n  end\r\nend\r\n"
    out = RetrodexOldNames.fix(src)
    assert_equal src.lines.size, out.lines.size
    assert_match(/alias fast_update update unless RetrodexOldNames\.done\?\('\d+:2'\)\r\n/, out)
    assert_equal out, RetrodexOldNames.fix(src)
    assert_nil RetrodexOldNames.fix(out)
  end

  def test_what_is_left_alone
    # looks already whether it has been there
    assert_nil RetrodexOldNames.fix("class Sprite\n  unless @done\n    alias old_x x\n  end\n  def x\n  end\nend\n")
    assert_nil RetrodexOldNames.fix("module Input\n  class << self\n    if !method_defined?(:old_press?)\n      alias :old_press? :press?\n      def press?(b)\n      end\n    end\n  end\nend\n")
    assert_nil RetrodexOldNames.fix("module Graphics\n  unless defined?(kept)\n    class << Graphics\n      alias kept update\n    end\n  end\n  def self.update\n  end\nend\n")
    # a class of the game: its own script writes the method again before
    assert_nil RetrodexOldNames.fix("class Game_Player\n  alias old_update update\n  def update\n  end\nend\n")
    # nothing in its place
    assert_nil RetrodexOldNames.fix("class Bitmap\n  alias size_of text_size\nend\n")
    assert_nil RetrodexOldNames.fix("class Bitmap\n  # alias a draw_text\n  def draw_text\n  end\nend\n")
  end

  # Luka's Scripting Utilities ask method_defined?, which does not know private methods.
  def test_private_initialize
    text = "class ColorT\n\talias init_org initialize unless self.method_defined?(:init_org)\n\tdef initialize(*a)\n\t\tinit_org(*a)\n\tend\nend\n"
    make = lambda do |src|
      Object.send(:remove_const, :ColorT) if Object.const_defined?(:ColorT)
      Object.const_set(:ColorT, Class.new { def initialize(r) = @r = r })
      2.times { eval(src, TOPLEVEL_BINDING) }
      ColorT.new(5).instance_variable_get(:@r)
    end
    assert_raises(SystemStackError) { make.(text) }
    assert_equal 5, make.(RetrodexOldNames.fix(text))
    assert_nil RetrodexOldNames.fix(text.gsub('initialize', 'other'))
  end
end

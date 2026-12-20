# Tests for the retrodex-save-check section of the engine preload
# (modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb).
# Run: ruby modules/retrodex-engine/test/retrodex_save_check_test.rb
require "minitest/autorun"
require "tmpdir"

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-save-check.*?^# <<< retrodex-save-check$/m] || raise("retrodex-save-check not found"), TOPLEVEL_BINDING, PRELOAD)

# Essentials' SpriteWindow wrapper (Xenoverse, script 42 line 2188-2225).
module ::Marshal
  class << self
    alias oldload load
    def load(port, *arg)
      oldpos = port.pos if port.is_a?(IO)
      begin
        oldload(port, *arg)
      rescue
        p [$!.class, $!.message, $!.backtrace]
        if port.is_a?(IO)
          port.pos = oldpos
          return port.read
        else
          return port
        end
      end
    end
  end
end

class Trainer; end

class RetrodexSaveCheckTest < Minitest::Test
  def setup
    @shown = []
    RetrodexSaveCheck.show = ->(t) { @shown << t }
    RetrodexSaveCheck.instance_variable_set(:@told, false)
    RetrodexSaveCheck.instance_variable_set(:@bad, {})
    RetrodexSaveCheck.instance_variable_set(:@hidden, [])
    $RETRODEX_LANG = "it"
    @dir = Dir.mktmpdir
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  def write_save(name, objs)
    path = File.join(@dir, name)
    File.open(path, "wb") { |f| objs.each { |o| Marshal.dump(o, f) } }
    path
  end

  # Like pbSetUpSystem: 4 loads from Game.rxdata, rescued by the game.
  def read_four(path)
    out = []
    File.open(path, "rb") { |f| 4.times { out << Marshal.load(f) } }
    out
  rescue StandardError
    out
  end

  def test_unknown_class_one_message_no_technical_popups
    # A save made by a game that has a Quest class, read by one that has not.
    Object.const_set(:Quest, Class.new { def initialize; @a = 1; end })
    path = write_save("Game.rxdata", [[Quest.new], 7, 8, 9])
    Object.send(:remove_const, :Quest)
    out, = capture_io { read_four(path) }
    assert_equal 1, @shown.size
    assert_includes @shown[0], "Salvataggio non compatibile"
    assert_includes @shown[0], "(Quest)"
    assert_equal "", out, "the game's technical popups are hidden"
    # Starting again later in the same game: no second message.
    capture_io { read_four(path) }
    assert_equal 1, @shown.size
  end

  def test_good_save_untouched
    path = write_save("Game.rxdata", [Trainer.new, 5, "sys", "pk"])
    out, = capture_io { assert_equal 5, read_four(path)[1] }
    assert_empty @shown
    assert_equal "", out
  end

  def test_game_data_files_not_treated_as_saves
    dir = File.join(@dir, "Data"); Dir.mkdir(dir)
    Object.const_set(:Quest, Class.new)
    path = File.join(dir, "Map001.rxdata")
    File.open(path, "wb") { |f| Marshal.dump(Quest.new, f) }
    Object.send(:remove_const, :Quest)
    out, = capture_io { File.open(path, "rb") { |f| Marshal.load(f) } }
    assert_empty @shown
    assert_includes out, "undefined class/module Quest", "other errors still printed by the game"
  end

  def test_english_fallback
    $RETRODEX_LANG = "de"
    Object.const_set(:Quest, Class.new)
    path = write_save("Game.rxdata", [Quest.new])
    Object.send(:remove_const, :Quest)
    capture_io { read_four(path) }
    assert_includes @shown[0], "Incompatible save"
  end
end

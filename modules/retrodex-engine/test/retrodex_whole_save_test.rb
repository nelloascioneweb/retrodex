# Tests for saves written completely or not at all (preload section
# "retrodex-whole-save"). Run: ruby modules/retrodex-engine/test/retrodex_whole_save_test.rb
require "minitest/autorun"
require "tmpdir"
require "fileutils"

module System
  def self.puts(_) end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
src = File.read(PRELOAD)
%w[retrodex-path retrodex-whole-save].each do |name|
  eval(src[/^# >>> #{name}.*?^# <<< #{name}$/m] || raise(name), TOPLEVEL_BINDING, PRELOAD)
end

class RetrodexWholeSaveTest < Minitest::Test
  def setup
    @old = Dir.pwd
    @dir = Dir.mktmpdir
    Dir.chdir(@dir)
    File.binwrite("Game.rxdata", "old save")
  end

  def teardown
    Dir.chdir(@old)
    FileUtils.rm_rf(@dir)
  end

  def files; Dir.children(".").sort; end

  def test_save_as_essentials_does
    value = File.open("Game.rxdata", "wb") { |f| Marshal.dump([1, 2], f); Marshal.dump("two", f); :done }
    assert_equal :done, value
    File.open("Game.rxdata", "rb") { |f| assert_equal [[1, 2], "two"], [Marshal.load(f), Marshal.load(f)] }
    assert_equal ["Game.rxdata"], files
  end

  def test_old_save_stays_while_writing
    File.open("Game.rxdata", "wb") do |f|
      f.write("half")
      f.flush
      assert_equal "old save", File.binread("Game.rxdata")
    end
    assert_equal "half", File.binread("Game.rxdata")
  end

  def test_error_keeps_the_old_save
    assert_raises(Errno::ENOSPC) { File.open("Game.rxdata", "wb") { |f| f.write("half"); raise Errno::ENOSPC } }
    assert_equal "old save", File.binread("Game.rxdata")
    assert_equal ["Game.rxdata"], files
  end

  def test_app_closed_while_saving
    pid = fork { File.open("Game.rxdata", "wb") { |f| f.write("half"); f.flush; Process.kill(:KILL, Process.pid); sleep } }
    Process.wait(pid)
    assert_equal "old save", File.binread("Game.rxdata")
    # What was left does not get in the way of the next save.
    File.open("Game.rxdata", "wb") { |f| f.write("next") }
    assert_equal "next", File.binread("Game.rxdata")
    assert_equal ["Game.rxdata"], files
  end

  def save_and_return
    File.open("Game.rxdata", "wb") { |f| f.write("returned"); return true }
  end

  def test_return_from_the_block
    assert save_and_return
    assert_equal "returned", File.binread("Game.rxdata")
  end

  def test_inside_a_rescue
    begin
      raise "something else"
    rescue RuntimeError
      File.open("Game.rxdata", "wb") { |f| f.write("saved") }
    end
    assert_equal "saved", File.binread("Game.rxdata")
  end

  # OneShot: The Pancake Episode saves in at_exit, when the app closes it.
  def test_saves_while_the_game_closes
    require "rbconfig"
    sections = %w[retrodex-path retrodex-whole-save].map { |name| File.read(PRELOAD)[/^# >>> #{name}.*?^# <<< #{name}$/m] }
    File.write("game.rb", <<~RUBY)
      module System; def self.puts(_) end; end
      #{sections.join("\n")}
      at_exit do
        File.open("Game.rxdata", "wb") { |f| f.write("saved on closing") }
        File.open("Other.rxdata", "wb") { |f| f.write("this too") }
      end
      begin
        raise SystemExit
      rescue IOError
      end
    RUBY
    assert system(RbConfig.ruby, "game.rb")
    assert_equal ["saved on closing", "this too"], [File.binread("Game.rxdata"), File.binread("Other.rxdata")]
    assert_equal %w[Game.rxdata Other.rxdata game.rb], files
  end

  def test_closed_by_the_game
    File.open("Game.rxdata", "wb") { |f| f.write("closed"); f.close }
    assert_equal "closed", File.binread("Game.rxdata")
  end

  def test_other_ways_and_files_are_untouched
    File.open("notes.txt", "w") { |f| f.write("x"); assert_equal ["Game.rxdata", "notes.txt"], files }
    File.open("New.rxdata", "wb") { |f| f.write("first") }
    f = File.open("New.rxdata", "wb")
    f.write("no block")
    f.close
    File.open("New.rxdata", "ab") { |g| g.write("+") }
    assert_equal "no block+", File.binread("New.rxdata")
    assert_equal "old save", File.open("Game.rxdata", "rb") { |g| g.read }
  end

  # As games do with Audio.bgm_play: the old method is called from the new one.
  def test_game_that_aliases_open
    pid = fork do
      File.singleton_class.class_eval do
        alias_method :old_open, :open
        def open(*args, &block) = old_open(*args, &block)
      end
      begin
        File.open("Game.rxdata", "wb") { |f| f.write("through the game") }
        exit!(File.binread("Game.rxdata") == "through the game" ? 0 : 1)
      rescue SystemStackError
        exit!(2)
      end
    end
    assert_equal 0, Process.wait2(pid)[1].exitstatus
  end

  def test_other_letter_case
    File.open("game.rxdata", "wb") { |f| f.write("same file") }
    assert_equal ["Game.rxdata"], files
    assert_equal "same file", File.binread("Game.rxdata")
  end
end

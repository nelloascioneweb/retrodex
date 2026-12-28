# Tests for the quicker search of missing pictures in Essentials 16-17
# (modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb,
# section "retrodex-file-char"). Run: ruby modules/retrodex-engine/test/retrodex_file_char_test.rb
require "minitest/autorun"
require "tmpdir"
require "fileutils"

module System
  LOG = []
  def self.puts(s) LOG << s.to_s end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
section = File.read(PRELOAD)[/^# >>> retrodex-file-char.*?^# <<< retrodex-file-char$/m] or raise "retrodex-file-char section not found"
eval(section, TOPLEVEL_BINDING, PRELOAD)

# The shape of the method in Essentials 16 and 17: three opens for each name.
GAME = <<~'RUBY'
  def safeExists?(f)
    ret=false
    File.open(f,"rb") { ret=true } rescue nil
    return ret
  end

  def canonicalize(c)
    c.split(/[\/\\]/).reject { |x| x == "." || x.empty? }.join("/")
  end

  def pbGetFileChar(file)
    file=canonicalize(file)
    if !(safeExists?("./Game.rgssad") || safeExists?("./Game.rgss2a"))
      return nil if !safeExists?(file)
      begin
        File.open(file,"rb"){|f|
           return f.read(1) # read one byte
        }
      rescue Errno::ENOENT, Errno::EINVAL, Errno::EACCES, Errno::EISDIR # (EISDIR: the preload gives EACCES, as Windows)
        return nil
      end
    end
    return "archive"
  end
RUBY

class RetrodexFileCharTest < Minitest::Test
  NAMES = ["Graphics/Characters/npc", "Graphics/Characters/npc.png", "Graphics/Characters/npc.gif",
           "Graphics/Characters/", "Graphics/Characters", "Graphics/Characters/.png", "",
           "Graphics/Characters/none.png", "./Graphics/Characters/npc.png", "Audio/SE/none.ogg",
           "Data/notes.txt", "Data/none.txt", "save.rxdata"]

  def setup
    @old = Dir.pwd
    @dir = Dir.mktmpdir("retrodex-file-char")
    Dir.chdir(@dir)
    FileUtils.mkdir_p(["Graphics/Characters", "Audio/SE", "Data"])
    File.binwrite("Graphics/Characters/npc.png", "\x89PNG")
    File.binwrite("Data/notes.txt", "notes")
    File.binwrite("save.rxdata", "S")
  end

  def teardown
    Dir.chdir(@old)
    FileUtils.rm_rf(@dir)
  end

  def game(fixed)
    o = Object.new
    src = fixed ? RetrodexFileChar.fix(GAME) : GAME
    o.instance_eval(src)
    o
  end

  def answers(o)
    NAMES.map { |n| o.send(:pbGetFileChar, n) }
  end

  def raised(o)
    n = 0
    t = TracePoint.new(:raise) { n += 1 }
    t.enable { answers(o) }
    n
  end

  def test_changes_one_line
    fixed = RetrodexFileChar.fix(GAME)
    refute_nil fixed
    added = fixed.lines - GAME.lines
    assert_equal ["  return nil if RetrodexFileChar.missing?(file)\n"], added
    assert_equal GAME.lines.length + 1, fixed.lines.length
    assert_nil RetrodexFileChar.fix(fixed)
  end

  def test_crlf_scripts_too
    fixed = RetrodexFileChar.fix(GAME.gsub("\n", "\r\n"))
    refute_nil fixed
    assert_includes fixed, "file=canonicalize(file)\r\n  return nil if RetrodexFileChar.missing?(file)\n"
  end

  def test_other_shapes_left_alone
    newer = "def pbGetFileChar(file)\n  canon_file = canonicalize(file)\n  if !safeExists?(canon_file)\n"
    assert_nil RetrodexFileChar.fix(newer)
    assert_nil RetrodexFileChar.fix(GAME.sub('if !(safeExists?("./Game.rgssad")', 'if !(MyCheck("./Game.rgssad")'))
    assert_nil RetrodexFileChar.fix(nil)
  end

  def test_same_answers
    assert_equal answers(game(false)), answers(game(true))
    assert_equal "\x89".b, game(true).send(:pbGetFileChar, "Graphics/Characters/npc.png").b
  end

  def test_missing_pictures_raise_nothing
    before, after = raised(game(false)), raised(game(true))
    assert_operator before, :>, 20
    # Left: the two archive checks of each name that is not a picture or sound
    # (Data/..., save), and of a picture that is there.
    assert_operator after, :<=, 2 * 4 + 2 * 2
    assert_operator after * 3, :<=, before
  end

  def test_a_picture_written_later_is_found
    o = game(true)
    assert_nil o.send(:pbGetFileChar, "Graphics/Characters/later.png")
    File.binwrite("Graphics/Characters/later.png", "L")
    assert_equal "L", o.send(:pbGetFileChar, "Graphics/Characters/later.png")
  end

  def test_games_in_an_archive_ask_as_before
    File.binwrite("Game.rgssad", "A")
    refute RetrodexFileChar.missing?("Graphics/Characters/none.png")
    assert_equal "archive", game(true).send(:pbGetFileChar, "Graphics/Characters/none.png")
    assert_equal answers(game(false)), answers(game(true))
  end

  def test_only_the_games_pictures_and_sounds
    assert RetrodexFileChar.missing?("Graphics/Characters/none.png")
    assert RetrodexFileChar.missing?("Audio/SE/none.ogg")
    assert RetrodexFileChar.missing?("Graphics/Characters")
    refute RetrodexFileChar.missing?("Data/none.txt")
    refute RetrodexFileChar.missing?("save.rxdata")
    refute RetrodexFileChar.missing?("Graphics/Characters/npc.png")
  end
end

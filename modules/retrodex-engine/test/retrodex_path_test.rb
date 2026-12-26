# Tests for the case-insensitive file name support in the engine preload
# (modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb,
# section "retrodex-path"). Run: ruby modules/retrodex-engine/test/retrodex_path_test.rb
# Needs a case-sensitive file system (Linux, as on Android).
require "minitest/autorun"
require "minitest/mock"
require "tmpdir"
require "fileutils"

module System
  LOG = []
  def self.puts(s) LOG << s.to_s end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
src = File.read(PRELOAD)
section = src[/^# >>> retrodex-path.*?^# <<< retrodex-path$/m] or raise "retrodex-path section not found"
eval(section, TOPLEVEL_BINDING, PRELOAD)

# Same logic as Pokémon Essentials v20/v21 (001_FileTests.rb): check, then
# open and read one byte; any open error means "not there".
def pbGetFileChar(file)
  return nil unless FileTest.exist?(file)
  begin
    File.open(file, "rb") { |f| return f.read(1) }
  rescue Errno::ENOENT, Errno::EINVAL, Errno::EACCES, Errno::EISDIR
    return nil
  end
end
def pbTryString(x) pbGetFileChar(x) ? x : nil end
def pbResolveBitmap(x)
  noext = x.sub(/\.(bmp|png|gif|jpg|jpeg)$/i, "")
  pbTryString(noext + ".png") || pbTryString(noext + ".gif")
end

class RetrodexPathTest < Minitest::Test
  def setup
    @old = Dir.pwd
    @dir = Dir.mktmpdir("retrodex-path")
    Dir.chdir(@dir)
    FileUtils.mkdir_p("Graphics/Pictures")
    IO.binwrite("Graphics/Pictures/guitariste.png", "PNG-g")
    IO.binwrite("Graphics/Pictures/PEPPER.png", "PNG-p")
    IO.binwrite("Graphics/Pictures/Vincent.png", "PNG-v")
    IO.binwrite("Graphics/Pictures/Elevef.png", "PNG-e")
    raise "case-insensitive file system: tests are meaningless" if File.retrodex_exact_exist?("graphics")
  end

  def teardown
    Dir.chdir(@old)
    FileUtils.rm_rf(@dir)
  end

  def test_portrait_resolves_with_different_case
    # Re:Union: \ml[Guitariste] -> file guitariste.png
    assert_equal "Graphics/Pictures/Guitariste.png", pbResolveBitmap("Graphics/Pictures/Guitariste")
    assert_equal "Graphics/Pictures/Pepper.png", pbResolveBitmap("Graphics/Pictures/Pepper")
    assert_equal "Graphics/Pictures/VINCENT.png", pbResolveBitmap("Graphics/Pictures/VINCENT")
    # Case seen on the phone (0.2.2, 15/12): Graphics/Faces does not exist,
    # then Graphics/Pictures/elevef.png -> real file Elevef.png.
    assert_nil pbResolveBitmap("Graphics/Faces/elevef")
    assert_equal "Graphics/Pictures/elevef.png", pbResolveBitmap("Graphics/Pictures/elevef")
  end

  def test_exist_and_open_agree
    p = "Graphics/Pictures/Guitariste.png"
    assert FileTest.exist?(p)
    assert File.file?(p)
    assert_equal "PNG-g", File.open(p, "rb") { |f| f.read }
    assert_equal "PNG-g", File.binread(p)
    assert_equal "PNG-g", File.read(p)
    assert_equal 5, File.size(p)
    assert File.new(p).close.nil?
  end

  def test_folder_case_differs_too
    assert_equal "PNG-g", File.binread("graphics/PICTURES/GUITARISTE.PNG")
    assert File.directory?("GRAPHICS/pictures")
  end

  def test_missing_file_still_missing
    p = "Graphics/Pictures/Richie.png"
    refute File.exist?(p)
    refute FileTest.exist?(p)
    assert_nil pbResolveBitmap("Graphics/Pictures/Richie")
    assert_raises(Errno::ENOENT) { File.open(p, "rb") }
    assert_raises(Errno::ENOENT) { File.binread(p) }
    assert System::LOG.any? { |l| l.include?("missing file: Graphics/Pictures/Richie") }
  end

  # Windows: opening a folder fails with EACCES, which Essentials rescues.
  def test_open_folder_is_eacces_like_windows
    Dir.mkdir("Graphics/Folder")
    assert_raises(Errno::EACCES) { File.open("Graphics/Folder", "rb") { |f| f.read(1) } }
    assert_raises(Errno::EACCES) { File.open("graphics/folder", "rb") }
  end

  def test_exact_name_untouched
    assert_equal "PNG-p", File.binread("Graphics/Pictures/PEPPER.png")
  end

  def test_new_files_seen_after_listing_cached
    refute File.exist?("Graphics/Pictures/Late.png") # caches the listing
    sleep 0.01
    IO.binwrite("Graphics/Pictures/late.png", "x")
    assert File.exist?("Graphics/Pictures/Late.png")
  end

  # A picture asked for on every frame costs one search, not one per frame.
  def test_same_picture_is_searched_once
    RetrodexPath.forget
    calls = 0
    count = ->(real) { ->(*a) { calls += 1; real.call(*a) } }
    exact = File.method(:retrodex_exact_exist?).to_proc
    File.stub(:retrodex_exact_exist?, count.(exact)) do
      200.times { refute File.exist?("Graphics/Pictures/Nobody.png") }
      200.times { assert File.exist?("Graphics/Pictures/Guitariste.png") }
      200.times { refute FileTest.exist?("./Game.rgssad") }
    end
    assert_operator calls, :<, 40
  end

  def test_changes_are_seen_at_once
    p = "Graphics/Pictures/Shot.png"
    refute File.exist?(p)
    File.open("Graphics/Pictures/shot.png", "wb") { |f| f.write("x") }
    assert File.exist?(p)
    File.rename("Graphics/Pictures/shot.png", "Graphics/Pictures/other.png")
    refute File.exist?(p)
    File.write("Graphics/Pictures/shot.png", "y")
    assert_equal "y", File.binread(p)
    assert File.exist?(p)
    File.delete("Graphics/Pictures/shot.png")
    refute File.exist?(p)
    refute File.directory?("Graphics/New")
    Dir.mkdir("Graphics/new")
    assert File.directory?("Graphics/New")
  end

  # Games wrap these with an alias of their own.
  def test_games_can_wrap_them_too
    File.singleton_class.class_eval do
      alias_method :game_delete, :delete
      def delete(*a) game_delete(*a) end
    end
    IO.binwrite("Graphics/gone.png", "x")
    assert File.exist?("Graphics/Gone.png")
    assert_equal 1, File.delete("Graphics/gone.png")
    refute File.exist?("Graphics/Gone.png")
  end

  def test_another_folder_has_its_own_files
    p = "Graphics/Pictures/Guitariste.png"
    assert File.exist?(p)
    Dir.mktmpdir do |other|
      Dir.chdir(other) { refute File.exist?(p) }
      assert File.exist?(p)
    end
  end

  # Files put there by something else than the scripts: seen after a moment.
  def test_kept_only_for_a_moment
    p = "Graphics/Pictures/Later.png"
    refute File.exist?(p)
    system("touch Graphics/Pictures/later.png")
    sleep RetrodexPath::KEEP + 0.1
    assert File.exist?(p)
  end

  def test_write_into_real_folder_keeps_name
    File.open("graphics/pictures/Save1.rxdata", "wb") { |f| f.write("s") }
    assert File.retrodex_exact_exist?("Graphics/Pictures/Save1.rxdata")
    # writing to an existing file with other case updates that file (as on Windows)
    File.open("Graphics/Pictures/SAVE1.rxdata", "wb") { |f| f.write("t") }
    assert_equal "t", File.binread("Graphics/Pictures/Save1.rxdata")
    refute File.retrodex_exact_exist?("Graphics/Pictures/SAVE1.rxdata")
  end

  def test_logs_resolution
    File.exist?("Graphics/Pictures/Guitariste.png")
    assert System::LOG.any? { |l| l == "[Retrodex] path case: Graphics/Pictures/Guitariste.png -> Graphics/Pictures/guitariste.png" }
    assert System::LOG.include?("[Retrodex] preload active: case-insensitive file names on")
  end

  # Desolation reads Data/!script_order.csv (CRLF) in text mode, as Windows
  # does: no "\r" may be left at the end of the lines.
  def test_text_files_read_like_windows
    File.binwrite("order.csv", "@Pokemon Desolation\r\nSettings\r\n")
    assert_equal ["@Pokemon Desolation", "Settings"], File.open("order.csv", "r") { |f| f.read.split("\n") }
    assert_equal "@Pokemon Desolation\nSettings\n", File.open("order.csv") { |f| f.read }
    assert_equal "@Pokemon Desolation\nSettings\n", File.read("order.csv")
    assert_equal ["Settings\n"], File.readlines("order.csv")[1, 1]
    # Binary reads and other files keep their bytes.
    assert_equal "@Pokemon Desolation\r\nSettings\r\n", File.open("order.csv", "rb") { |f| f.read }
    assert_equal "@Pokemon Desolation\r\nSettings\r\n", File.binread("order.csv")
    File.binwrite("Game.rxdata", "a\r\nb")
    assert_equal "a\r\nb", File.open("Game.rxdata") { |f| f.read }
  end

end

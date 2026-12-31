# Tests for Pathname on phones (engine preload, section "retrodex-pathname"):
# the engine has only its C half. Each test is a Ruby of its own, without its
# pathname.rb. Run: ruby modules/retrodex-engine/test/retrodex_pathname_test.rb
require "minitest/autorun"
require "open3"
require "rbconfig"
require "tmpdir"

class RetrodexPathnameTest < Minitest::Test
  PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
  SECTION = File.read(PRELOAD)[/^# >>> retrodex-pathname .*?^# <<< retrodex-pathname$/m] or raise "retrodex-pathname section not found"
  LIB, ARCH = RbConfig::CONFIG.values_at("rubylibdir", "rubyarchdir")

  # What the script prints, with a load path that has pathname.so and no pathname.rb (or both).
  def run_ruby(script, preload: true, lib: false)
    paths = lib ? [LIB, ARCH] : [ARCH]
    code = "$LOAD_PATH.replace(#{paths.inspect})\n#{SECTION if preload}\n#{script}"
    out, status = Open3.capture2e(RbConfig.ruby, "--disable-gems", "-w", "-", stdin_data: code)
    [out, status.success?]
  end

  def test_a_phone_without_the_preload_has_no_parent
    out, ok = run_ruby('require "pathname"; p Pathname.new("/a/b").parent', preload: false)
    refute ok
    assert_match(/undefined method .parent'/, out)
  end

  # As Rejuvenation does with its save folder, slashes included.
  def test_parent_of_the_save_folder
    out, ok = run_ruby('require "pathname"; puts Pathname.new("/data/saves/Rejuvenation-14.0-joiplay.jgp//").parent')
    assert ok, out
    assert_equal "/data/saves\n", out
  end

  def test_same_answers_as_ruby
    script = <<~'RUBY'
      require "pathname"
      a = Pathname.new("/one/two/../three/./four.txt")
      puts a.cleanpath, a.parent, a + "../x", a / "y", a.join("b", "../c"), a.absolute?, a.relative?, a.root?
      puts a.each_filename.to_a.inspect, a.ascend.map(&:to_s).inspect, a.descend.map(&:to_s).inspect
      puts Pathname.new("/one/two/b").relative_path_from(Pathname.new("/one/c"))
      puts Pathname.new("rel/x").parent.parent, Pathname.new("/").parent, Pathname.new("/").root?
      puts Pathname.new(ENV["T"]).children.map { |c| c.basename.to_s }.sort.inspect
    RUBY
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "A.rxdata"), "")
      Dir.mkdir(File.join(dir, "sub"))
      ENV["T"] = dir
      ours, ok = run_ruby(script)
      assert ok, ours
      real, = run_ruby(script, preload: false, lib: true)
      assert_equal real, ours
    end
  ensure
    ENV.delete("T")
  end

  # A game with the whole library, and computers: Ruby's own half, with no warnings.
  def test_a_game_with_its_own_pathname
    out, ok = run_ruby('require "pathname"; puts Pathname.new("/a/b").parent, Pathname.instance_method(:parent).source_location[0]', lib: true)
    assert ok, out
    assert_equal "/a\n#{File.join(LIB, "pathname.rb")}\n", out
  end

  def test_nothing_happens_without_pathname
    out, ok = run_ruby('require "stringio"; p defined?(Pathname)')
    assert ok, out
    assert_equal "nil\n", out
  end
end

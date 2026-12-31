# Tests for what a phone lacks of Ruby's library when a game does not bring it
# (engine preload, section "retrodex-ruby-library"): half of Pathname, and
# Gem::Version. Each test is a Ruby of its own, without those files. Run: ruby modules/retrodex-engine/test/retrodex_ruby_library_test.rb
require "minitest/autorun"
require "open3"
require "rbconfig"
require "tmpdir"

class RetrodexRubyLibraryTest < Minitest::Test
  PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
  SECTION = File.read(PRELOAD)[/^# >>> retrodex-ruby-library .*?^# <<< retrodex-ruby-library$/m] or raise "retrodex-ruby-library section not found"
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

  VERSIONS = <<~'RUBY'
    require "rubygems"
    $VERBOSE = nil # the real one advises against nil, which old saves have
    list = %w[14.0.27 14.0.32 14.0.9 14.0.10 13.5 14.0 14 14.0.0 14.0.0-beta.1 14.0.0-beta.12 14.0.0.a 15.0.0-alpha.0 14.1-2 0] + [nil, ""]
    list.product(list) { |a, b| print Gem::Version.new(a) <=> Gem::Version.new(b), " " }
    puts Gem::Version.new("14.0.27") < Gem::Version.new("14.0.32"), Gem::Version.new("1.2.3").bump, Gem::Version.new("1.2.b").release
    puts Gem::Version.correct?("x y").inspect, Gem::Version.create("3.1").segments.inspect, Gem::Version.new("2.0").prerelease?
    begin; Gem::Version.new("x y"); rescue ArgumentError => e; puts e.message; end
  RUBY

  # Rejuvenation opening a save (report 277).
  def test_versions_without_rubygems
    out, ok = run_ruby(VERSIONS, preload: false)
    refute ok
    assert_match(/cannot load such file -- rubygems/, out)
    ours, ok = run_ruby(VERSIONS)
    assert ok, ours
    real, ok = run_ruby(VERSIONS, preload: false, lib: true)
    assert ok, real
    assert_equal real, ours
  end

  def test_a_game_with_its_own_rubygems
    out, ok = run_ruby('require "rubygems"; puts Gem::Version.instance_method(:bump).source_location[0]', lib: true)
    assert ok, out
    assert_equal "#{File.join(LIB, "rubygems/version.rb")}\n", out
  end

  def test_other_missing_libraries_still_raise
    out, ok = run_ruby('begin; require "rubygems/no_such"; rescue LoadError => e; puts e.message; end')
    assert ok, out
    assert_equal "cannot load such file -- rubygems/no_such\n", out
  end
end

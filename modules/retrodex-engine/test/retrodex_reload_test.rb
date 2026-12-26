# Tests for the retrodex-reload section of the engine preload
# (modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb):
# on iPhone a second game runs in the same Ruby as the first one.
# Run: ruby modules/retrodex-engine/test/retrodex_reload_test.rb
require "minitest/autorun"

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
SECTION = File.read(PRELOAD)[/^# >>> retrodex-reload.*?^# <<< retrodex-reload$/m] or raise "retrodex-reload not found"

class RetrodexReloadTest < Minitest::Test
  # What the preload does to File.read (alias + wrapper, then a prepended hook).
  def first_game_hooks
    Object.const_set(:RdxGame, Module.new)
    RdxGame.const_set(:FileClassRead, Module.new { def read(p, *a, **k) super end })
    class << File
      alias_method :rdx_exact_read, :read
      define_method(:read) { |p, *a, **k, &b| rdx_exact_read(p, *a, **k, &b) }
    end
    File.singleton_class.prepend(RdxGame::FileClassRead)
  end

  # What engine patch 0105 does after the game: methods back, constants gone.
  def reset_after_game
    class << File
      remove_method :read
      remove_method :rdx_exact_read
    end
    Object.send(:remove_const, :RdxGame)
  end

  def test_second_game_reads_files
    first_game_hooks
    stale = File.singleton_class.ancestors.first
    reset_after_game
    eval(SECTION, TOPLEVEL_BINDING, PRELOAD)
    assert_empty stale.instance_methods(false)
    first_game_hooks # the second game installs the same hooks again
    assert_equal File.binread(__FILE__), File.read(__FILE__)
  ensure
    reset_after_game rescue nil
  end

  # Xenoverse opened, left and opened again on iPhone, with what the engine does
  # around it: patch 0105 puts Ruby back, then the engine wraps Marshal.load and
  # reads the scripts BEFORE this preload runs. Run apart, on the real module.
  def test_xenoverse_opens_again
    src = File.read(PRELOAD)
    mod = src[/^\tENGINE_LOAD = Marshal.*?^\tmodule XvdLoad\n.*?^\tend\n/m] or flunk "XvdLoad not found"
    code = <<~RUBY
      MOD = #{("module RetrodexXeno\n" + mod + "end\n").dump}
      SECTION = #{SECTION.dump}
      S = Marshal.singleton_class
      BASE = S.instance_method(:load)
      DATA_ = Marshal.dump([[1, "Main", "x"]])
      def engine_starts # filesystem-binding.cpp, fileIntBindingInit
        S.send(:alias_method, :_mkxp_load_alias, :load)
        S.send(:define_method, :load) { |*a| _mkxp_load_alias(*a) }
        Marshal.load(DATA_) == [[1, "Main", "x"]] or abort "wrong scripts"
      end
      def game_ends # engine patch 0105
        Object.send(:remove_const, :RetrodexXeno)
        S.send(:remove_method, :_mkxp_load_alias)
        S.send(:define_method, :load, BASE)
      end
      3.times do
        engine_starts
        eval(SECTION, TOPLEVEL_BINDING)
        Marshal.load(DATA_)
        eval(MOD, TOPLEVEL_BINDING)
        S.prepend(RetrodexXeno::XvdLoad)
        Marshal.load(DATA_) == [[1, "Main", "x"]] or abort "wrong data"
        game_ends
      end
      engine_starts # another game after it
      eval(SECTION, TOPLEVEL_BINDING)
      Marshal.load(DATA_) == [[1, "Main", "x"]] or abort "wrong data after"
      print "ok"
    RUBY
    require "open3"
    out, err, = Open3.capture3(RbConfig.ruby, "-", stdin_data: code)
    assert_equal "ok", out, err[0, 600]
  end

  # The engine's own Ruby around each game (patches 0105 and 0106).
  def engine_ruby(name)
    text = %w[0105-ios-reset-ruby-between-games 0106-ios-keep-zlib-between-games].map { |f|
      File.read(File.expand_path("../../../engine/ios/patches/#{f}.patch", __dir__))
    }.first.lines.grep(/^[+ ]/).map { |l| l[1..] }.join
    text[/\*#{name} =\n(.*?);\n/m, 1].scan(/"((?:[^"\\]|\\.)*)"/).map { |m| eval("\"#{m[0].gsub("#", "\\#")}\"") }.join
  end

  # What Essentials games do (Opalo: 050_SpriteWindow, 178_Titulo), one after
  # another in the same Ruby. The first one also has a $mouse.
  def test_another_essentials_game
    game = <<~'RUBY'
      module ::Marshal
        class << self
          if !@oldloadAliased
            alias oldload load
            @oldloadAliased = true
          end
          def neverload; @@neverload; end
          @@neverload = false
          def load(port, *arg) = oldload(port, *arg)
        end
      end
      Marshal.load(Marshal.dump([1])) == [1] or abort "wrong data"
    RUBY
    code = <<~RUBY
      $VERBOSE = nil
      SECTION = #{SECTION.dump}
      GAME = #{game.dump}
      FORGET = #{engine_ruby("retrodexForgetGame").dump}
      #{engine_ruby("retrodexRecordBaseline")}
      # Which start already has this correction (an update can arrive between two games).
      from = ARGV[0].to_i
      4.times do |i|
        section, game, forget = SECTION, GAME, FORGET
        section = section.sub(/^\\tn = RetrodexReload\\.forget.*$/, "") if i < from
        eval(section, TOPLEVEL_BINDING)
        abort "$mouse still there in start \#{i}" if defined?($mouse) && $mouse.leftClick?
        eval(game, TOPLEVEL_BINDING)
        $mouse = Struct.new(:leftClick?).new(false) if i == 0
        eval(forget, TOPLEVEL_BINDING)
        Object.const_set(:SECTION, section) unless defined?(SECTION)
        Object.const_set(:GAME, game) unless defined?(GAME)
        Object.const_set(:FORGET, forget) unless defined?(FORGET)
      end
      print "ok"
    RUBY
    require "open3"
    2.times do |from|
      out, err, = Open3.capture3(RbConfig.ruby, "-", from.to_s, stdin_data: code)
      assert_equal "ok", out, err[0, 600]
    end
  end

  # A variable watched by the first game is not watched in the second one.
  def test_watchers_of_the_first_game_are_gone
    seen = []
    trace_var(:$rdx_watched, proc { |v| seen << v })
    $rdx_watched = 1
    eval(SECTION, TOPLEVEL_BINDING, PRELOAD)
    $rdx_watched = 2
    assert_equal [1], seen
  ensure
    untrace_var(:$rdx_watched)
  end

  def test_live_modules_are_kept
    m = Module.new { def rdx_live; 1 end }
    Object.const_set(:RdxLive, m)
    String.prepend(RdxLive)
    eval(SECTION, TOPLEVEL_BINDING, PRELOAD)
    assert_equal 1, "x".rdx_live
  ensure
    Object.send(:remove_const, :RdxLive) rescue nil
  end
end

# Tests for the retrodex-linked section of the engine preload
# (modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb):
# on iPhone socket and the other extensions linked into the engine can be set up
# only once, and the next game needs them too.
# Run: ruby modules/retrodex-engine/test/retrodex_linked_test.rb
require "minitest/autorun"
require "open3"

ROOT = File.expand_path("../../..", __dir__)
PRELOAD = File.join(ROOT, "modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb")
SECTION = File.read(PRELOAD)[/^# >>> retrodex-linked.*?^# <<< retrodex-linked$/m] or raise "retrodex-linked not found"
# What the engine really runs around each game (the C strings of patch 0105).
ENGINE = File.read(File.join(ROOT, "engine/ios/patches/0105-ios-reset-ruby-between-games.patch"))
             .scan(/^[+ ]    (".*?");?$/).map { |(s)| eval(s.gsub("\#{", "\\\#{")) }.join
BASELINE, FORGET = ENGINE.split(/(?<=^end\n)(?=begin\n)/)

class RetrodexLinkedTest < Minitest::Test
  def run_ruby(body)
    code = <<~RUBY
      # As with extensions linked into the program: the second time there is none.
      module Kernel
        ONCE = {}
        alias_method :real_require, :require
        def require(f)
          return real_require(f) unless f.end_with?('.so') || f == 'stringio'
          raise LoadError, "cannot load such file -- \#{f}" if ONCE[f]
          real_require(f).tap { ONCE[f] = true }
        end
      end
      #{BASELINE}
      SECTION = #{SECTION.dump}
      FORGET = #{FORGET.dump}
      # (Not a method nor constants: those go away with the first game.)
      section, forget = SECTION, FORGET
      game = lambda do |&play|
        eval(section, TOPLEVEL_BINDING)
        play.call
      ensure
        eval(forget, TOPLEVEL_BINDING)
      end
      $stdout.sync = true
      #{body}
    RUBY
    out, err, = Open3.capture3(RbConfig.ruby, "--disable-gems", "-", stdin_data: code)
    [out, err]
  end

  USE = <<~RUBY
    require 'socket'
    require 'stringio'
    server = TCPServer.new('127.0.0.1', 0)
    client = TCPSocket.new('127.0.0.1', server.addr[1])
    peer = server.accept
    client.write('hi'); client.close
    peer.wait_readable(1) or raise 'not readable'
    raise 'wrong data' unless peer.read == 'hi' && StringIO.new('ok').read == 'ok'
    server.close
  RUBY

  def test_engine_strings_found
    assert_includes BASELINE, "$__retrodex_base = begin"
    assert_includes FORGET, "$LOADED_FEATURES.replace"
  end

  def test_without_the_section_the_second_game_stops
    out, = run_ruby("section = ''\n2.times { begin; game.call { #{USE} }; print 'ok '; rescue LoadError => e; print e.message; end }")
    assert_equal "ok cannot load such file -- socket.so", out
  end

  def test_every_game_gets_sockets
    out, err = run_ruby("3.times { game.call { #{USE} }; raise 'still there' if defined?(TCPSocket); print 'ok ' }")
    assert_equal "ok ok ok ", out, err
  end

  # A game that wraps a method of a socket: the next one wraps the original.
  def test_changes_of_the_previous_game_go_away
    out, err = run_ruby(<<~RUBY)
      3.times do
        game.call do
          require 'socket'
          raise 'old alias' if TCPSocket.method_defined?(:old_addr) || TCPSocket.const_defined?(:MINE, false)
          class TCPSocket
            MINE = 1 unless const_defined?(:MINE, false)
            alias old_addr addr
            def addr(*a) old_addr(*a) end
          end
          #{USE}
        end
        print 'ok '
      end
    RUBY
    assert_equal "ok ok ok ", out, err
  end

  def test_missing_files_still_raise
    out, = run_ruby("2.times { game.call { begin; require 'retrodex_none.so'; rescue LoadError; print 'none '; end } }")
    assert_equal "none none ", out
  end

  # Android and computers: no store, Ruby's require is left alone.
  def test_nothing_without_the_engine_store
    code = "before = Kernel.instance_method(:require)\n#{SECTION}\nprint Kernel.instance_method(:require) == before"
    out, err, = Open3.capture3(RbConfig.ruby, "-", stdin_data: code)
    assert_equal "true", out, err
  end
end

# Makes a tiny RPG Maker XP "game" for the automatic tests on the iPhone
# simulator: no RTP, no assets, only a script that draws on the screen, writes
# a marker file and quits. Usage: ruby make_test_game.rb <output folder>
require 'zlib'
require 'fileutils'

out = ARGV[0] or abort 'usage: make_test_game.rb <folder>'
FileUtils.mkdir_p(File.join(out, 'Data'))
File.write(File.join(out, 'Game.ini'), <<~INI.gsub("\n", "\r\n"))
  [Game]
  Library=RGSS104E.dll
  Scripts=Data\\Scripts.rxdata
  Title=Retrodex Test
  RTP1=
  RTP2=
  RTP3=
INI

main = <<~'RUBY'
  log = []
  begin
    # Games change the engine's classes like this (alias + redefine). When a
    # second game runs in the same app session, this must not stack up.
    class Bitmap
      alias retrodex_test_old_draw_text draw_text
      def draw_text(*args); $retrodex_test_draws = ($retrodex_test_draws || 0) + 1; retrodex_test_old_draw_text(*args); end
    end
    log << "== run (previous game's global: #{$retrodex_test_draws.inspect})"
    log << "ruby #{RUBY_VERSION} #{RUBY_PLATFORM}"
    log << "platform #{System.platform rescue '?'}"
    log << "zlib #{Zlib::ZLIB_VERSION rescue 'missing'}"
    # Extensions linked into the engine, also in the second run (report 196).
    require 'socket'
    require 'stringio'
    require 'io/wait' # adds its methods to Ruby's own IO
    log << "socket #{TCPSocket.instance_method(:addr) && IO.instance_method(:ready?) && StringIO.new('ok').read}"
    log << "preload #{defined?(Win32API) ? 'Win32API ok' : 'no Win32API'}"
    # What the start before left in Ruby (see the end) is thrown away now, with
    # that game's screen long gone: the app closed here (Nello's iPad, 26/12).
    log << "kept from before: #{(Kernel.instance_variable_get(:@retrodex_kept) || []).size}"
    Kernel.instance_variable_set(:@retrodex_kept, nil)
    GC.start
    bg = Sprite.new
    bg.bitmap = Bitmap.new(640, 480)
    bg.bitmap.fill_rect(0, 0, 640, 480, Color.new(91, 63, 217))
    bg.bitmap.fill_rect(20, 20, 600, 440, Color.new(22, 11, 58))
    bg.bitmap.font.size = 40
    bg.bitmap.draw_text(0, 150, 640, 60, 'Retrodex su iPhone', 1)
    bg.bitmap.font.size = 22
    bg.bitmap.draw_text(0, 230, 640, 30, "mkxp-z + Ruby #{RUBY_VERSION}", 1)
    box = Sprite.new
    box.bitmap = Bitmap.new(48, 48)
    box.bitmap.fill_rect(0, 0, 48, 48, Color.new(124, 255, 196))
    box.y = 330
    frames = 0
    t0 = Time.now
    (ENV['RETRODEX_TEST_FRAMES'] || 600).to_i.times do |i|
      box.x = 40 + (i * 4) % 560
      Graphics.update
      Input.update
      frames += 1
      if i == 300
        # What the engine drew (independent of what iOS shows).
        snap = Graphics.snap_to_bitmap
        c = snap.get_pixel(320, 240)
        log << "snap center #{c.red.to_i},#{c.green.to_i},#{c.blue.to_i}"
        dir = ENV['RETRODEX_SAVE_DIR'].to_s
        snap.to_file(File.join(dir.empty? ? '.' : dir, 'snap.png')) rescue log << "to_file #{$!.message}"
      end
    end
    view = Viewport.new(0, 0, 64, 64)
    kept = [view, Sprite.new(view), Plane.new, Tilemap.new(view), Window.new]
    20.times { kept << Sprite.new.tap { |k| k.bitmap = Bitmap.new(32, 32) } }
    Kernel.instance_variable_set(:@retrodex_kept, kept)
    log << "frames #{frames} in #{(Time.now - t0).round(2)} s"
    log << "screen #{Graphics.width}x#{Graphics.height}"
    log << "draw_text calls #{$retrodex_test_draws}"
    log << "encoding #{"\xe0".force_encoding('Windows-1252').encode('UTF-8') rescue 'missing'}"
  rescue Exception => e
    log << "ERROR #{e.class}: #{e.message}"
    log.concat(e.backtrace.first(10)) if e.backtrace
  ensure
    begin
      dir = ENV['RETRODEX_SAVE_DIR'].to_s
      dir = '.' if dir.empty?
      File.open(File.join(dir, 'retrodex-test.txt'), 'a') { |f| f.write(log.join("\n") + "\n") }
    rescue Exception
    end
  end
  exit
RUBY

scripts = [[1, 'Main', Zlib::Deflate.deflate(main)]]
File.binwrite(File.join(out, 'Data', 'Scripts.rxdata'), Marshal.dump(scripts))
puts "Test game written to #{out}"

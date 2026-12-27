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
    # Smooth movement on a map made of sprites (RETRODEX_TEST_BETWEEN=1). The
    # engine for iPhone draws pictures in between two frames of the game, with
    # what moved placed part of the way back (engine/ios/patches/0112, 0116).
    # A map as the CustomTilemap of Essentials 16 to 19 makes it: the ground
    # is one picture larger than the screen, scrolled by showing another part
    # of it and drawn anew a tile further on at its edge; trees and roofs are
    # one sprite per tile, handed out again in list order at every frame.
    # Each picture in between has to be, to the pixel, the picture of the
    # whole map a few pixels back. On an iPad with 0.2.22 the ground stayed
    # where it was and a line of grass showed through the trees.
    if ENV['RETRODEX_TEST_BETWEEN'] == '1' && Graphics.respond_to?(:retrodex_between)
      Graphics.retrodex_between(0) # from now on, on any screen
      # Every frame is to be drawn: one left out because the one before was
      # slow would be twice as far from the last that was.
      skips = Graphics.frameskip
      Graphics.frameskip = false
      bg.visible = box.visible = false
      w, h, t = Graphics.width, Graphics.height, 32
      map_view = Viewport.new(0, 0, w, h)
      seed = 7
      dice = lambda { seed = (seed * 1103515245 + 12345) & 0x7fffffff; seed >> 8 }
      set = Bitmap.new(8 * t, t)
      8.times do |i|
        set.fill_rect(i * t, 0, t, t, Color.new(20 + 30 * i, 250 - 25 * i, 90))
        set.fill_rect(i * t + 3 + i, 5, 9, 6 + 2 * i, Color.new(255, 255, 255))
      end
      trees = Array.new(100) { Array.new(100) { dice.call % 5 < 2 ? nil : dice.call % 8 } }
      ground = Sprite.new(map_view)
      ground.z = 0
      pictures = [Bitmap.new(w + 320, h + 320), Bitmap.new(w + 320, h + 320)]
      tiles = []
      ox = oy = 40 * t
      gx, gy, shown = ox - 160, oy - 160, nil
      paint = lambda do
        shown = shown == 0 ? 1 : 0
        b = pictures[shown]
        b.clear
        (gy / t).upto((gy + b.height - 1) / t) do |y|
          (gx / t).upto((gx + b.width - 1) / t) do |x|
            b.fill_rect(x * t - gx, y * t - gy, t, t, Color.new((x * 37 + y * 11) % 200 + 30, (x * 53 + y * 7) % 200 + 30, (x * 17 + y * 29) % 200 + 30))
            b.fill_rect(x * t - gx + 2, y * t - gy + 2, 5, 3, Color.new(0, 0, 0))
          end
        end
        ground.bitmap = b
      end
      place = lambda do |cx, cy, follow|
        if follow
          before = [gx, gy]
          gx -= t if cx - gx < t
          gy -= t if cy - gy < t
          gx += t if cx - gx + w > w + 320 - t
          gy += t if cy - gy + h > h + 320 - t
          paint.call if shown.nil? || before != [gx, gy]
        end
        ground.src_rect.set(cx - gx, cy - gy, w, h)
        count = 0
        (cy / t - 1).upto((cy + h) / t + 1) do |y|
          (cx / t - 1).upto((cx + w) / t + 1) do |x|
            id = trees[y][x] or next
            s = (tiles[count] ||= Sprite.new(map_view).tap { |n| n.bitmap = set })
            s.src_rect.set(id * t, 0, t, t)
            s.x, s.y, s.z, s.visible = x * t - cx, y * t - cy, y * t - cy + 64, true
            count += 1
          end
        end
        count.upto(tiles.size - 1) { |i| tiles[i].visible = false }
      end
      made = wrong = none = frame = 0
      first = nil
      bad = []
      [[0, 4, 40], [0, -4, 40], [4, 0, 40], [-4, 0, 40], [4, 4, 24], [0, 8, 20], [-8, 0, 20], [0, 0, 3], [0, -4, 12]].each do |dx, dy, steps|
        steps.times do
          ox += dx
          oy += dy
          place.call(ox, oy, true)
          Graphics.update
          next if (frame += 1) < 3
          [1 / 3.0, 0.5, 2 / 3.0].each do |back|
            got = Graphics.retrodex_between(back)
            next none += 1 unless got
            # The whole map that much of the way back, drawn as a frame.
            place.call(ox - (dx * back).round, oy - (dy * back).round, false)
            want = Graphics.snap_to_bitmap
            place.call(ox, oy, false)
            Graphics.snap_to_bitmap.dispose # the engine is told the true places again
            made += 1
            a, b = got.raw_data, want.raw_data
            unless a == b
              wrong += 1
              bad << frame
              # Where the first one differs: rows and columns of the screen.
              first ||= begin
                rows = (0...h).select { |y| a[y * w * 4, w * 4] != b[y * w * 4, w * 4] }
                cols = (0...w).select { |x| rows.any? { |y| a[(y * w + x) * 4, 4] != b[(y * w + x) * 4, 4] } }
                "frame #{frame}, step #{dx},#{dy}, #{back.round(2)} back, rows #{rows.first}-#{rows.last}, columns #{cols.first}-#{cols.last}"
              end
            end
            got.dispose
            want.dispose
          end
        end
      end
      line = "between: #{made} pictures, #{wrong} wrong, #{none} not drawn#{first && " (first: #{first}; frames #{bad.uniq.first(12).join(' ')})"}"
      Graphics.frameskip = skips
      log << line
      System.puts("[Retrodex test] #{line}") rescue nil
      ([ground] + tiles).each(&:dispose)
      (pictures + [set]).each(&:dispose)
      map_view.dispose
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

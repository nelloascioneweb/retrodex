# A small game of our own that is as heavy as the big ones, to measure a real
# iPhone without anybody else's game: no assets, only shapes drawn here.
#   ruby stress_game.rb <output folder>
# First what single calls cost ("one call"), then
# five parts of 12 seconds, over and over, with the speed on the screen and in
# stress.txt in the saves folder:
#   empty    nothing but the counter
#   rows     two slanted shadows redrawn on every frame, one row at a time
#            (as Elite Battle games did: about 220 copies per frame)
#   blocks   the same shadows, rows that shift together copied at once
#   crowd    a map with 300 characters, all of them updated on every frame
#   near     the same map, only the characters on the screen updated
# Asked for: 40 frames per second, as Xenoverse does.
require 'zlib'
require 'fileutils'

out = ARGV.fetch(0)
FileUtils.mkdir_p(File.join(out, 'Data'))
File.write(File.join(out, 'Game.ini'),
           "[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Speed Test\r\n")
main = <<~'RUBY'
  $RETRODEX_FIRST_TIME = false
  Graphics.frame_rate = 40
  DIR = ENV['RETRODEX_SAVE_DIR'].to_s.empty? ? '.' : ENV['RETRODEX_SAVE_DIR']
  def now; Process.clock_gettime(Process::CLOCK_MONOTONIC); end
  def say(line)
    File.open(File.join(DIR, 'stress.txt'), 'a') { |f| f.puts line }
    # The only way out of a real iPhone is its system log: System.puts reaches
    # the engine's log, which the test app copies there (app.patch).
    STDERR.puts "[stress] #{line}"
    System.puts("[stress] #{line}") if defined?(System) && System.respond_to?(:puts)
  end

  ground = Sprite.new
  ground.bitmap = Bitmap.new(640, 480)
  15.times { |y| 20.times { |x|
    ground.bitmap.fill_rect(x * 32, y * 32, 32, 32, (x + y).odd? ? Color.new(60, 120, 70) : Color.new(70, 135, 80)) } }

  body = Bitmap.new(160, 110)
  110.times { |y| w = (Math.sin(y * 3.1416 / 110) * 150).to_i
    body.fill_rect((160 - w) / 2, y, w, 1, Color.new(0, 0, 0, 110)) }
  shadows = [[90, 330], [390, 180]].map { |x, y|
    s = Sprite.new; s.bitmap = Bitmap.new(280, 110); s.x = x; s.y = y; s.z = 10; s }

  sheet = Bitmap.new(128, 192)
  16.times { |i| sheet.fill_rect((i % 4) * 32 + 6, (i / 4) * 48 + 4, 20, 40, Color.new(90 + i * 10, 80, 220 - i * 10)) }
  people = Array.new(300) { |i|
    s = Sprite.new; s.bitmap = sheet; s.src_rect = Rect.new(0, 0, 32, 48); s.z = 20
    { s: s, x: (i * 97) % 3200, y: (i * 61) % 2400, p: i % 4 } }

  board = Sprite.new
  board.z = 1000
  board.bitmap = Bitmap.new(640, 150)
  board.bitmap.font.size = 24
  results = {}
  show = lambda do |title|
    b = board.bitmap
    b.clear
    b.fill_rect(0, 0, 640, 150, Color.new(0, 0, 0, 190))
    b.draw_text(10, 4, 620, 26, title)
    results.each_with_index { |(k, v), i| b.draw_text(10 + (i % 2) * 315, 34 + (i / 2) * 28, 310, 26, "#{k}: #{v}") }
  end

  shift = ->(row) { (row * 0.9).to_i }
  parts = {
    'empty' => ->(_) {},
    'rows' => lambda { |_|
      shadows.each { |s| s.bitmap.clear
        110.times { |r| s.bitmap.blt(shift[r], r, body, Rect.new(0, r, 160, 1)) } } },
    'blocks' => lambda { |f|
      next unless f % 12 == 0
      shadows.each { |s| s.bitmap.clear
        (0...110).slice_when { |a, b| shift[a] != shift[b] }.each { |g|
          s.bitmap.blt(shift[g[0]], g[0], body, Rect.new(0, g[0], 160, g.size)) } } },
    'crowd' => ->(f) { people.each { |c| walk(c, f, true) } },
    'near' => ->(f) { people.each { |c| walk(c, f, false) } }
  }
  # What a character of these games does on a frame: place, step, picture, tone.
  def walk(c, f, all)
    x = c[:x] - (f * 4) % 2560
    y = c[:y] - (f * 2) % 1920
    s = c[:s]
    unless all || (x > -32 && x < 640 && y > -48 && y < 480)
      s.visible = false
      return
    end
    s.visible = true
    s.x = x; s.y = y; s.z = 20 + y
    s.src_rect.set(((f / 8 + c[:p]) % 4) * 32, c[:p] * 48, 32, 48)
    s.tone.set(0, 0, 0, 0)
    s.zoom_x = s.zoom_y = 1.0
    s.opacity = 255
    s.bush_depth = 0
  end

  say "== start ruby #{RUBY_VERSION} #{RUBY_PLATFORM} screen #{Graphics.width}x#{Graphics.height}"
  # What one call costs: the time in the call, and with the picture that ends it
  # (the phone may do the work only then). Real games make hundreds in a frame.
  big = Bitmap.new(832, 704)
  big.fill_rect(0, 0, 832, 704, Color.new(40, 90, 60))
  tile = Bitmap.new(32, 32)
  tile.fill_rect(0, 0, 32, 32, Color.new(200, 90, 60))
  glass = Bitmap.new(32, 32)
  glass.fill_rect(4, 4, 24, 24, Color.new(20, 90, 160, 120))
  mon = Bitmap.new(192, 192)
  mon.fill_rect(30, 30, 130, 130, Color.new(220, 60, 90))
  all = Rect.new(0, 0, 32, 32)
  at = ->(i) { [(i * 37) % 800, (i * 53) % 670] }
  shown = Sprite.new
  shown.bitmap = big
  ops = {
    'copy tile on ground' => [400, ->(i) { big.blt(*at[i], tile, all) }],
    'copy glass on ground' => [400, ->(i) { big.blt(*at[i], glass, all) }],
    'copy glass, half opacity' => [400, ->(i) { big.blt(*at[i], glass, all, 128) }],
    'copy on an empty picture' => [400, ->(i) { mon.clear if i % 30 == 0; mon.blt((i % 5) * 32, (i % 30) / 5 * 32, tile, all) }],
    'copy in turn on two pictures' => [400, ->(i) { (i.odd? ? big : mon).blt((i * 37) % 160, (i * 53) % 160, glass, all) }],
    'stretch copy' => [200, ->(i) { x, y = at[i]; big.stretch_blt(Rect.new(x, y, 48, 48), glass, all) }],
    'fill a line' => [400, ->(i) { big.fill_rect(*at[i], 60, 1, Color.new(i % 255, 0, 0)) }],
    'new picture 192x192' => [100, ->(i) { b = Bitmap.new(192, 192); b.blt(0, 0, mon, mon.rect); b.dispose }],
    'write 10 letters' => [60, ->(i) { big.draw_text(*at[i], 200, 30, "Letters #{i}") }],
    'read a pixel, unchanged' => [2000, ->(i) { mon.get_pixel(i % 192, 90) }],
    'read a pixel, small, changed' => [60, ->(i) { mon.blt(0, 0, glass, all); mon.get_pixel(i, 90) }],
    'read a pixel, large, changed' => [60, ->(i) { big.blt(0, 0, glass, all); big.get_pixel(i, 90) }],
    'set a pixel' => [400, ->(i) { mon.set_pixel(i % 192, 50, Color.new(1, 2, 3)) }],
    'all pixels of 192x192' => [30, ->(_) { mon.blt(0, 0, glass, all); mon.raw_data }],
    'change the hue 192x192' => [30, ->(_) { mon.hue_change(30) }]
  }
  ops.each do |name, (times, op)|
    show["one call: #{name}"]
    3.times { Graphics.update }
    done = 0
    a = now
    while done < times && now - a < 2
      op[done]
      done += 1
    end
    b = now
    Graphics.update
    say format('one call: %s: %.3f ms (with the picture %.3f), %d calls', name, (b - a) * 1000 / done, (now - a) * 1000 / done, done)
  rescue StandardError => e
    say "one call: #{name}: #{e.class}: #{e.message[0, 80]}"
  end
  shown.dispose
  [big, tile, glass, mon].each(&:dispose)

  round = 0
  loop do
    round += 1
    parts.each do |name, work|
      shadows.each { |s| s.visible = %w[rows blocks].include?(name) }
      people.each { |c| c[:s].visible = false }
      show["#{name}   (round #{round})"]
      20.times { Graphics.update; Input.update }
      frames = 0; script = 0.0; long = []
      start = last = now
      while last - start < 12
        a = now
        work[frames]
        script += now - a
        Graphics.update
        Input.update
        t = now
        long << (t - last) * 1000
        last = t
        frames += 1
      end
      long.sort!
      fps = frames / (last - start)
      results[name] = format('%.1f fps, script %.1f ms', fps, script * 1000 / frames)
      say format('%s round %d: %.1f fps, script %.2f ms, slowest 1%% %.1f ms, longest %.1f ms',
                 name, round, fps, script * 1000 / frames, long[(long.size * 0.99).to_i], long[-1])
    end
  end
RUBY
RubyVM::InstructionSequence.compile(main)
File.binwrite(File.join(out, 'Data', 'Scripts.rxdata'), Marshal.dump([[1, 'Main', Zlib::Deflate.deflate(main)]]))
puts "Speed test game written to #{out}"

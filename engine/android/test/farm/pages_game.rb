# A small game of our own that shows pages of text one after the other, as the
# summary of a Pokemon does, and looks whether the page before is really gone.
#   ruby pages_game.rb <output folder>
# mode.txt in the game's folder: what is done to another picture meanwhile.
#   none   nothing
#   zero   an empty rectangle is cleared (retrodex-read-pictures in 0.2.28)
#   one    one point is filled with its own colour
#   app    its points are read: the app's preload does the rest
# A second word is the picture filter.
require 'zlib'
require 'fileutils'

out = ARGV.fetch(0)
FileUtils.mkdir_p(File.join(out, 'Data'))
File.write(File.join(out, 'Game.ini'),
           "[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Pages Test\r\n")
main = <<~'RUBY'
  $RETRODEX_FIRST_TIME = false
  Graphics.frame_rate = 40
  MODE, FILTER = File.read('mode.txt').split
  def say(line)
    System.puts("[pages] #{MODE} #{FILTER}: #{line}")
  end
  Graphics.retrodex_filter = FILTER if FILTER && Graphics.respond_to?(:retrodex_filter=)
  PIXEL = Bitmap.method_defined?(:retrodex_read_pixel) ? :retrodex_read_pixel : :get_pixel

  view = Viewport.new(0, 0, Graphics.width, Graphics.height)
  ground = Sprite.new(view)
  ground.bitmap = Bitmap.new(512, 384)
  ground.bitmap.fill_rect(0, 0, 512, 384, Color.new(30, 30, 30))
  ground.bitmap.fill_rect(0, 60, 200, 200, Color.new(200, 50, 50))
  icon = Bitmap.new(64, 28)
  icon.fill_rect(0, 0, 64, 28, Color.new(90, 200, 80))
  ball = Bitmap.new(32, 32)
  ball.fill_rect(8, 8, 16, 16, Color.new(240, 60, 60))
  other = Bitmap.new(96, 96)
  other.fill_rect(10, 10, 60, 60, Color.new(200, 180, 90))
  page = Sprite.new(view)
  page.z = 10
  page.bitmap = b = Bitmap.new(512, 384)
  b.font.size = 28
  WORDS = [%w[Natura Morso Rotolamento Foglielama], %w[PS Attacco Difesa Velocita]]

  def write(b, x, y, text, color, shadow)
    b.font.color = shadow
    b.draw_text(x + 2, y, 200, 32, text)
    b.draw_text(x, y + 2, 200, 32, text)
    b.draw_text(x + 2, y + 2, 200, 32, text)
    b.font.color = color
    b.draw_text(x, y, 200, 32, text)
  end

  say "start, screen #{Graphics.width}x#{Graphics.height}, filter #{Graphics.retrodex_filter rescue '-'}"
  tries = old = boxes = 0
  24.times do |n|
    odd = n % 2
    b.clear
    b.blt(20, 20, ball, ball.rect)
    b.blt(40, 24, ball, ball.rect)
    WORDS[odd].each_with_index { |w, i| write(b, 240 + odd * 30, 80 + i * 60, w, Color.new(248, 248, 248), Color.new(104, 104, 104)) }
    b.blt(odd == 0 ? 440 : 360, 300, icon, icon.rect)
    case MODE
    when 'zero', 'one', 'app'
      c = other.send(MODE == 'app' ? :get_pixel : PIXEL, 0, 0)
      other.clear_rect(0, 0, 0, 0) if MODE == 'zero'
      other.fill_rect(0, 0, 1, 1, c) if MODE == 'one'
    end
    (MODE == 'app' ? 30 : 12).times { Graphics.update; Input.update }
    # Most pages are not read: reading makes the chip finish its work.
    next unless n % 6 > 3
    tries += 1
    old += 1 if b.send(PIXEL, odd == 0 ? 380 : 480, 314).alpha > 0
    # The corner of a text's box, where no letter is, and of the second ball.
    boxes += 1 if b.send(PIXEL, 240 + odd * 30 + 3, 80 + 60 + 1).alpha > 0 || b.send(PIXEL, 66, 50).alpha > 0
  end
  say "RESULT pages #{tries}, page before still there #{old}, boxes behind the texts #{boxes}"
  200.times { Graphics.update; Input.update }
  say 'done'
  exit
RUBY
RubyVM::InstructionSequence.compile(main)
File.binwrite(File.join(out, 'Data', 'Scripts.rxdata'), Marshal.dump([[1, 'Main', Zlib::Deflate.deflate(main)]]))

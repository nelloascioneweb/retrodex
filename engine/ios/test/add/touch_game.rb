# A tiny game that writes down the keys it gets from the buttons on the screen.
#   ruby touch_game.rb <output folder>
# With "fast" instead of "type": twelve times, one line each, with short waits
# once the word is whole. A shorter one waits long, with "type" too: between two
# of its taps the test itself can stop for many seconds (14 on the largest
# iPhone), and that is no lost letter. The keyboard stays closed for a few seconds, for the test to see it.
# With "type" after the folder: one that asks for a name, as games do (on
# every frame), and writes down what was typed once nothing more comes: three
# times, with the keyboard closed in between.
# A third word is the game's title, for a second copy with saves of its own.
# Both skip the page with the controls that waits for A at a first start.
require 'zlib'
require 'fileutils'

out = ARGV.fetch(0)
FileUtils.mkdir_p(File.join(out, 'Data'))
File.write(File.join(out, 'Game.ini'),
           "[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=#{ARGV[2] || { 'type' => 'Type', 'fast' => 'Fast' }.fetch(ARGV[1], 'Touch')} Test\r\n")
main = <<~'RUBY'
  $RETRODEX_FIRST_TIME = false
  dir = ENV['RETRODEX_SAVE_DIR'].to_s
  dir = '.' if dir.empty?
  s = Sprite.new
  s.bitmap = Bitmap.new(640, 480)
  s.bitmap.fill_rect(0, 0, 640, 480, Color.new(91, 63, 217))
  keys = %i[UP DOWN LEFT RIGHT C X Z D Q W A]
  speed = nil
  12000.times do
    Graphics.update
    Input.update
    if ENV['RETRODEX_SPEED'] != speed
      speed = ENV['RETRODEX_SPEED']
      File.open(File.join(dir, 'speeds.txt'), 'a') { |f| f.puts speed }
    end
    keys.each { |k| File.open(File.join(dir, 'touches.txt'), 'a') { |f| f.puts k } if Input.triggerex?(k) }
  end
  exit
RUBY
type = <<~'RUBY'
  $RETRODEX_FIRST_TIME = false
  dir = ENV['RETRODEX_SAVE_DIR'].to_s
  dir = '.' if dir.empty?
  s = Sprite.new
  s.bitmap = Bitmap.new(640, 480)
  s.bitmap.fill_rect(0, 0, 640, 480, Color.new(20, 140, 120))
  s.bitmap.fill_rect(40, 40, 560, 100, Color.new(255, 255, 255))
  wait = 120
  names = 0
  text = ''
  quiet = 0
  20000.times do
    Graphics.update
    Input.update
    next if (wait -= 1) > 0
    break if names == 3
    Input.text_input = true
    more = Input.gets.to_s
    text += more
    quiet = more.empty? ? quiet + 1 : 0
    next unless quiet > (text.size < 'ciao'.size ? 1600 : 300) && text.size >= 3
    File.open(File.join(dir, 'typed.txt'), 'a') { |f| f.print(text, ' ') }
    Input.text_input = false
    names += 1
    text = ''
    quiet = 0
    wait = 240
  end
  exit
RUBY
main = type if ARGV[1] == 'type'
if ARGV[1] == 'fast'
  main = type.sub('names == 3', 'names == 12').sub("'ciao'.size ? 1600 : 300", "'caprioletasdorata'.size ? 1600 : 80").sub('wait = 240', 'wait = 160').sub('20000.times', '80000.times')
             .sub('typed.txt', 'fast.txt').sub("f.print(text, ' ')", 'f.puts text')
end
File.binwrite(File.join(out, 'Data', 'Scripts.rxdata'), Marshal.dump([[1, 'Main', Zlib::Deflate.deflate(main)]]))

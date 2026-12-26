# A tiny game that writes down the keys it gets from the buttons on the screen.
#   ruby touch_game.rb <output folder>
# With "type" after the folder: one that asks for a name, as games do (on
# every frame), and writes down what was typed when A is pressed.
require 'zlib'
require 'fileutils'

out = ARGV.fetch(0)
FileUtils.mkdir_p(File.join(out, 'Data'))
File.write(File.join(out, 'Game.ini'),
           "[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=#{ARGV[1] == 'type' ? 'Type' : 'Touch'} Test\r\n")
main = <<~'RUBY'
  dir = ENV['RETRODEX_SAVE_DIR'].to_s
  dir = '.' if dir.empty?
  s = Sprite.new
  s.bitmap = Bitmap.new(640, 480)
  s.bitmap.fill_rect(0, 0, 640, 480, Color.new(91, 63, 217))
  keys = %i[UP DOWN LEFT RIGHT C X Z D Q W A]
  12000.times do
    Graphics.update
    Input.update
    keys.each { |k| File.open(File.join(dir, 'touches.txt'), 'a') { |f| f.puts k } if Input.triggerex?(k) }
  end
  exit
RUBY
type = <<~'RUBY'
  dir = ENV['RETRODEX_SAVE_DIR'].to_s
  dir = '.' if dir.empty?
  s = Sprite.new
  s.bitmap = Bitmap.new(640, 480)
  s.bitmap.fill_rect(0, 0, 640, 480, Color.new(20, 140, 120))
  s.bitmap.fill_rect(40, 40, 560, 100, Color.new(255, 255, 255))
  text = ''
  12000.times do |i|
    Graphics.update
    Input.update
    next if i < 120
    Input.text_input = true
    more = Input.gets.to_s
    text += more
    # The letter C is also the key that button A sends.
    if more.empty? && Input.triggerex?(:C) && text.size >= 3
      File.write(File.join(dir, 'typed.txt'), text)
      Input.text_input = false
      s.bitmap.fill_rect(40, 40, 560, 100, Color.new(91, 63, 217))
      300.times { Graphics.update; Input.update }
      break
    end
  end
  exit
RUBY
main = type if ARGV[1] == 'type'
File.binwrite(File.join(out, 'Data', 'Scripts.rxdata'), Marshal.dump([[1, 'Main', Zlib::Deflate.deflate(main)]]))

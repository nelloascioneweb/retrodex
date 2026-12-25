# A tiny game that writes down the keys it gets from the buttons on the screen.
#   ruby touch_game.rb <output folder>
require 'zlib'
require 'fileutils'

out = ARGV.fetch(0)
FileUtils.mkdir_p(File.join(out, 'Data'))
File.write(File.join(out, 'Game.ini'),
           "[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Touch Test\r\n")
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
File.binwrite(File.join(out, 'Data', 'Scripts.rxdata'), Marshal.dump([[1, 'Main', Zlib::Deflate.deflate(main)]]))

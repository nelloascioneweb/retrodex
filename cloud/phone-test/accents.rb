# encoding: utf-8
# Small RPG Maker XP "game" for accents.mjs. It reads and writes files as games
# do, in a folder that may have accents, then counts how many times it was
# played in its save, as a real save would go on.
def check(what, ok)
  $bad = (defined?($bad) && $bad ? $bad + ', ' : '') + what unless ok
end
begin
  dir = Dir.pwd
  # The spare way for older engines (rubyLoadpath) leaves this name in bytes.
  check 'whole path', File.read(File.join(dir, 'Game.ini')).include?('Title=')
  check 'whole path with accents', File.read(File.join(dir, 'Data/Città.txt')) == 'ciao'
  check 'relative path', File.exist?('Data/Città.txt')
  check 'glob', Dir.glob('Data/*.txt').map { |f| f.dup.force_encoding('UTF-8') } == ['Data/Città.txt']
  check 'load_data', load_data('Data/Città.rxdata') == [1, 2]
  check 'zlib', Zlib::Inflate.inflate(Zlib::Deflate.deflate('ciao')) == 'ciao'
  File.write('Data/Però.rb', '$loaded = true')
  require './Data/Però'
  check 'require', $loaded
  check 'picture', Bitmap.new('Graphics/Pictures/Città').width > 0
rescue Exception => e
  $bad = "#{$bad} #{e.class}: #{e.message} #{(e.backtrace || []).first}"
end
path = File.join(ENV['RETRODEX_SAVE_DIR'], 'Game.rxdata')
before = File.exist?(path) ? File.binread(path)[/\d+/].to_i : 0
Graphics.resize_screen(512, 384)
back = Sprite.new
back.bitmap = Bitmap.new(512, 384)
back.bitmap.fill_rect(0, 0, 512, 384, Color.new(91, 63, 217))
back.bitmap.font.size = 32
back.bitmap.draw_text(0, 150, 512, 60, $bad ? 'Something failed' : "Played #{before} times", 1)
60.times { Graphics.update }
File.open(path, 'wb') { |f| f.write($bad ? "bad after #{before}: #{$bad}" : "plays #{before + 1}") }
80.times { Graphics.update }
exit

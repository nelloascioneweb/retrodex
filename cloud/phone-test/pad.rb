# RPG Maker XP "game" for pad.mjs: writes in a file which buttons it got.
path = File.join(ENV['RETRODEX_SAVE_DIR'], 'pressed.txt')
Graphics.resize_screen(512, 384)
back = Sprite.new
back.bitmap = Bitmap.new(512, 384)
back.bitmap.font.size = 32
seen = nil
loop do
  Graphics.update
  Input.update
  now = [Input.dir4, Input.press?(Input::C) ? 'C' : '-', Input.press?(Input::B) ? 'B' : '-'].join(' ')
  next if now == seen
  seen = now
  File.open(path, 'a') { |f| f.puts(now) }
  back.bitmap.fill_rect(0, 0, 512, 384, Color.new(91, 63, 217))
  back.bitmap.draw_text(0, 150, 512, 60, now, 1)
end

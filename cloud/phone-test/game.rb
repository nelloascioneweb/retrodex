# Small RPG Maker XP "game" for run.mjs: counts how many times it was played
# in its save file, as a real save would go on.
path = File.join(ENV['RETRODEX_SAVE_DIR'], 'Game.rxdata')
before = File.exist?(path) ? File.binread(path)[/\d+/].to_i : 0
Graphics.resize_screen(512, 384)
back = Sprite.new
back.bitmap = Bitmap.new(512, 384)
back.bitmap.fill_rect(0, 0, 512, 384, Color.new(91, 63, 217))
back.bitmap.font.size = 40
back.bitmap.draw_text(0, 150, 512, 60, "Played #{before} times", 1)
Audio.bgm_play('Audio/BGM/Town', 100, 100)
120.times do
  Graphics.update
  Input.update
end
File.open(path, 'wb') { |f| f.write("plays #{before + 1}") }
40.times { Graphics.update }
exit

# Small RPG Maker XP "game" for test/window.mjs: draws, moves, writes a save.
log = []
begin
  log << "ruby #{RUBY_VERSION} #{RUBY_PLATFORM}"
  log << "preload #{defined?(Win32API) ? 'ok' : 'ERROR missing'}, desktop #{$RETRODEX_DESKTOP.inspect}, screen #{$RETRODEX_SCREEN.inspect}"
  log << "user folders #{%w[USERPROFILE APPDATA LOCALAPPDATA].map { |k| ENV[k].inspect }.join(' ')}"
  log << "keys #{Win32API.new('user32', 'GetAsyncKeyState', 'i', 'i').call(0x41).inspect}"
  Graphics.resize_screen(512, 384)
  back = Sprite.new
  back.bitmap = Bitmap.new(512, 384)
  back.bitmap.fill_rect(0, 0, 512, 384, Color.new(91, 63, 217))
  back.bitmap.font.size = 40
  back.bitmap.draw_text(0, 150, 512, 60, 'Retrodex', 1)
  320.times do
    Graphics.update
    Input.update
  end
  log << "game screen #{Graphics.width}x#{Graphics.height}, window scale #{Graphics.scale}"
  shot = Graphics.snap_to_bitmap
  c = shot.get_pixel(5, 5)
  log << "colour #{c.red.to_i},#{c.green.to_i},#{c.blue.to_i}#{' ERROR' unless c.red.to_i == 91}"
  dir = ENV['RETRODEX_SAVE_DIR']
  shot.to_file(File.join(dir, 'picture.png'))
  # As the oldest games do: next to the game.
  File.open('Game1.rxdata', 'wb') { |f| Marshal.dump([1, 2], f) }
rescue Exception => e
  log << "ERROR #{e.class}: #{e.message}" << e.backtrace.to_a.first(10).join("\n")
ensure
  File.open(File.join(ENV['RETRODEX_SAVE_DIR'], 'Game.rxdata'), 'wb') { |f| f.write(log.join("\n")) }
end
exit

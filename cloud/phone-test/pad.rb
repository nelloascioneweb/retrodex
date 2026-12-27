# RPG Maker XP "game" for pad.mjs: writes in a file which buttons it got, and in
# the log how fast it went at 2x and 3x (its frames, then the clock it reads).
path = File.join(ENV['RETRODEX_SAVE_DIR'], 'pressed.txt')
Graphics.resize_screen(512, 384)
back = Sprite.new
back.bitmap = Bitmap.new(512, 384)
back.bitmap.font.size = 32
seen = nil
real = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
speed = ENV['RETRODEX_SPEED']
from = [real.call, Graphics.frame_count, System.uptime]
loop do
  Graphics.update
  Input.update
  if ENV['RETRODEX_SPEED'] != speed
    time = real.call - from[0]
    frames = (Graphics.frame_count - from[1]) / time / Graphics.frame_rate
    clock = (System.uptime - from[2]) / time
    System.puts(format('speed %s, reached %.2fx, clock %.2fx', speed, frames, clock)) if speed.to_i > 1
    speed = ENV['RETRODEX_SPEED']
    from = [real.call, Graphics.frame_count, System.uptime]
  end
  now = [Input.dir4, Input.press?(Input::C) ? 'C' : '-', Input.press?(Input::B) ? 'B' : '-'].join(' ')
  next if now == seen
  seen = now
  File.open(path, 'a') { |f| f.puts(now) }
  back.bitmap.fill_rect(0, 0, 512, 384, Color.new(91, 63, 217))
  back.bitmap.draw_text(0, 150, 512, 60, now, 1)
end

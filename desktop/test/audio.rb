# A "game" for test/audio.mjs: music that never ends, and what the test asks for.
dir = ENV['RETRODEX_SAVE_DIR']
$RETRODEX_FIRST_TIME = false
now = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
Audio.bgm_play('Audio/BGM/song', 100, 100)
last = told = did = now.call
longest = 0.0
turn = 0
until File.exist?(File.join(dir, 'end'))
  Graphics.update
  if File.exist?(File.join(dir, 'cut'))
    # A jingle stopped while the music still makes room for it, then a new song.
    Audio.me_play('Audio/SE/beep', 80, 100)
    4.times { Graphics.update }
    Audio.me_stop
    20.times { Graphics.update }
    Audio.bgm_stop
    Audio.bgm_play('Audio/BGM/song', 100, 100)
    File.delete(File.join(dir, 'cut'))
  end
  t = now.call
  longest = [longest, t - last].max
  last = t
  if t - told > 0.2
    told = t
    File.write(File.join(dir, 'now.tmp'), format('%.2f %.2f %.2f', t, Audio.bgm_pos, longest))
    File.rename(File.join(dir, 'now.tmp'), File.join(dir, 'now')) rescue nil
    if File.exist?(File.join(dir, 'busy'))
      # As in a battle: cries, jingles, another music, fades.
      turn += 1
      Audio.se_play('Audio/SE/beep', 80, 100)
      case turn % 12
      when 2 then Audio.me_play('Audio/SE/beep', 80, 100)
      when 5 then Audio.bgm_fade(300)
      when 7 then Audio.bgm_play('Audio/BGM/song', 90, 100, 10)
      when 9 then Audio.bgm_stop
      when 10 then Audio.bgm_play('Audio/BGM/song', 100, 100)
      when 11 then Audio.me_stop
      end
    elsif turn > 0
      turn = 0
      Audio.me_stop
      Audio.bgm_play('Audio/BGM/song', 100, 100)
    end
  end
end
exit

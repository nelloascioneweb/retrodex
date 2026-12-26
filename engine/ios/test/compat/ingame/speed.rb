# Speed of the game's scripts on a map, and where their time goes ("speed").
# CFG[:find] = words of a message: the map is the one that has them (a player's
# video shows the message, not the number). Results in speed.txt:
#   scripts  time of a frame without drawing (the budget at 40 fps is 25 ms)
#   fps      with drawing; never above the game's own frame rate
#   then the methods most often running, sampled while the scripts run alone.
# The simulator draws without a GPU: only the scripts compare with a phone.
module QA
	class << self
		def speed_map
			words = CFG[:find].to_s.b
			ids = map_ids
			found = words.empty? ? [] : ids.select { |i| File.binread(format('Data/Map%03d.rxdata', i)).include?(words) }
			log('speed', "maps with the words: #{found.inspect}")
			found.each do |i|
				load_data(format('Data/Map%03d.rxdata', i)).events.each_value do |e|
					return [i, e.x, e.y + 1] if Marshal.dump(e).b.include?(words)
				end
			end
			[$game_map.map_id, $game_player.x, $game_player.y]
		end

		def speed_clock
			Process.clock_gettime(Process::CLOCK_MONOTONIC)
		end

		# go: walks left and right, through everything.
		def speed_frames(count, go, draw)
			$game_player.instance_variable_set(:@through, true)
			scripts = 0
			start = speed_clock
			count.times do |i|
				$qa_dir = go ? ((i / 60).even? ? 4 : 6) : 0
				Graphics.qa_update if draw
				Input.update
				t = speed_clock
				$scene.update
				scripts += speed_clock - t
			end
			$qa_dir = nil
			[scripts / count * 1000, count / (speed_clock - start)]
		end

		def speed_profile(count)
			main = Thread.current
			own, all, n, on = Hash.new(0), Hash.new(0), 0, true
			sampler = Thread.new do
				while on
					sleep 0.002
					bt = main.backtrace_locations or next
					bt = bt.reject { |l| l.path.to_s =~ /preload/ && l.label.to_s =~ /speed_|part_speed/ }
					next if bt.empty?
					n += 1
					name = ->(l) { "#{File.basename(l.path.to_s)}:#{l.label}" }
					own["#{name[bt[0]]}:#{bt[0].lineno}"] += 1
					bt.map(&name).uniq.each { |x| all[x] += 1 }
				end
			end
			sampler.priority = 3
			speed_frames(count, true, false)
			on = false
			sampler.join
			log('speed', "#{n} samples; running (with what it calls):")
			all.sort_by { |_, v| -v }.first(45).each { |k, v| log('speed', format('  %5.1f%%  %s', 100.0 * v / n, k)) }
			log('speed', 'the line itself:')
			own.sort_by { |_, v| -v }.first(30).each { |k, v| log('speed', format('  %5.1f%%  %s', 100.0 * v / n, k)) }
		end

		def part_speed
			setup_game
			Object.class_eval { def pbGetTimeNow; Time.local(2026, 12, 25, $qa_hour || 12, 30, 0); end }
			Input.singleton_class.prepend(Module.new do
				%i[dir4 dir8].each { |m| define_method(m) { $qa_dir || super() } }
			end)
			id, x, y = speed_map
			log('cur', "speed #{id}")
			$game_temp.player_new_map_id = id
			$game_temp.player_new_x = x
			$game_temp.player_new_y = y
			$game_temp.player_new_direction = 2
			$scene.transfer_player
			$game_temp.transition_processing = false
			Graphics.transition(0)
			log('speed', "map #{id} #{$game_map.width}x#{$game_map.height}, #{$game_map.events.size} events, at #{x},#{y}, frame rate #{Graphics.frame_rate}")
			# The last round has the events' commands running, as in play.
			[[12, true], [23, true], [23, false]].each do |hour, tour|
				$qa_hour, $qa_tour = hour, tour
				log('cur', "speed #{id} #{hour} #{tour}")
				speed_frames(60, false, true)
				[false, true].each do |go|
					gc = GC.stat(:time), GC.count
					ms, fps = speed_frames(240, go, true)
					log('speed', format("%d:30 events %s\t%s\tscripts %.1f ms\tfps %.1f\tGC %d ms in %d runs", hour, tour ? 'still' : 'running', go ? 'moving' : 'standing', ms, fps, GC.stat(:time) - gc[0], GC.count - gc[1]))
				end
				shot("speed_#{hour}_#{tour}")
				speed_profile(400)
			end
		ensure
			$qa_dir = nil
			$qa_tour = true
		end
	end
end

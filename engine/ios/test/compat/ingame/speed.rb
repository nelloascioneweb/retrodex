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

# Single frames that come late while the player walks, seen as a jerk ("walk").
# The average hides them: Opalo on Nello's iPad ran at 36.5-39 of 40 frames per
# second with half of each frame to spare. Results in walk.txt, for the first
# map and the ones with the most events:
#   how long the scripts of a frame take: the usual one, one in 20, one in 100,
#   the longest; how many are over 3 times the usual, how many of those had
#   Ruby freeing memory, and how many came at the end of a step.
# Then what the pictures of the characters cost: how many are updated a frame,
# how many of those are far off the screen, and the same walk leaving those out
# (rounds of both in turn, so that a busy computer slows both down).
# Then the same walk with every call timed (slower, so only to compare calls):
# what the longest frames were doing.
module QA
	class << self
		def walk_maps
			most = map_ids.sort_by { |i| -load_data(format('Data/Map%03d.rxdata', i)).events.size }.first(3)
			[$game_map.map_id, *most].uniq
		end

		def walk_to(id)
			map = load_data(format('Data/Map%03d.rxdata', id))
			$game_temp.player_new_map_id = id
			$game_temp.player_new_x = map.width / 2
			$game_temp.player_new_y = map.height / 2
			$game_temp.player_new_direction = 2
			$scene.transfer_player
			$game_temp.transition_processing = false
			Graphics.transition(0)
		end

		# Each frame: [ms of the scripts, ms freeing memory, end of a step?]
		def walk_frames(count)
			$game_player.instance_variable_set(:@through, true)
			frames = Array.new(count)
			count.times do |i|
				$qa_dir = (i / 90).even? ? 4 : 6
				Graphics.qa_update
				Input.update
				at = [$game_player.x, $game_player.y]
				gc, t = GC.stat(:time), speed_clock
				yield true if block_given?
				$scene.update
				yield false if block_given?
				frames[i] = [(speed_clock - t) * 1000, GC.stat(:time) - gc, at != [$game_player.x, $game_player.y]]
			end
			frames
		ensure
			$qa_dir = nil
		end

		# Put in front of the game's own Sprite_Character, once its scripts are in.
		module WalkSprites
			def update
				n = $qa_sprites or return super
				n[:all] += 1
				far = QA.far_sprite?(self)
				n[:far] += 1 if far
				# Once more after leaving, so that it stays where it cannot be seen.
				return if far && @qa_far && $qa_skip
				@qa_far = far
				from = QA.speed_clock
				super
				n[far ? :far_ms : :near_ms] += (QA.speed_clock - from) * 1000
			end
		end

		def far_sprite?(sprite)
			char = sprite.character
			return false unless char.is_a?(Game_Event) && char.animation_id == 0
			view = sprite.viewport
			x = char.screen_x - (view ? view.ox : 0)
			y = char.screen_y - (view ? view.oy : 0)
			w = sprite.src_rect.width + 128
			h = sprite.src_rect.height + 128
			x < -w || y < -128 || x > Graphics.width + w || y > Graphics.height + h
		end

		def walk_sprites
			Sprite_Character.prepend(WalkSprites) unless Sprite_Character.ancestors.include?(WalkSprites)
			times = { false => [], true => [] }
			counts = { false => Hash.new(0), true => Hash.new(0) }
			6.times do |i|
				$qa_skip = i.odd?
				$qa_sprites = counts[$qa_skip]
				times[$qa_skip].concat(walk_frames(180).map(&:first))
			end
			times.each do |skip, list|
				list.sort!
				n = counts[skip]
				log('walk', format('  %s: scripts %.1f ms, one in 20 %.1f, one in 100 %.1f; a frame %.1f sprites, %.1f far; %.2f ms near, %.2f ms far',
					skip ? 'far sprites left out' : 'all sprites', list[list.size / 2], list[list.size * 95 / 100], list[list.size * 99 / 100],
					*[:all, :far, :near_ms, :far_ms].map { |k| n[k].to_f / list.size }))
			end
		ensure
			$qa_skip = $qa_sprites = nil
		end

		def walk_calls(count)
			main, stack, totals, kept = Thread.current, [], nil, []
			tp = TracePoint.new(:call, :c_call, :return, :c_return) do |e|
				next unless totals && Thread.current == main
				if e.event == :call || e.event == :c_call
					stack << speed_clock
				elsif (from = stack.pop)
					ms = (speed_clock - from) * 1000
					totals["#{e.defined_class}##{e.method_id}"] += ms if ms > 0.2
				end
			end
			begin
				frames = walk_frames(count) do |start|
					if start
						stack.clear
						totals = Hash.new(0)
						tp.enable
					else
						tp.disable
						kept << totals
						totals = nil
					end
				end
			ensure
				tp.disable
			end
			frames.each_index.sort_by { |i| -frames[i][0] }.first(6).each do |i|
				log('walk', format('  frame %d: %.1f ms, memory %d ms%s', i, *frames[i].first(2), frames[i][2] ? ', end of a step' : ''))
				kept[i].sort_by { |_, v| -v }.first(14).each { |k, v| log('walk', format('    %6.1f ms  %s', v, k)) }
			end
		end

		def part_walk
			setup_game
			Object.class_eval { def pbGetTimeNow; Time.local(2026, 12, 25, 12, 30, 0); end }
			Input.singleton_class.prepend(Module.new do
				%i[dir4 dir8].each { |m| define_method(m) { $qa_dir || super() } }
			end)
			walk_maps.each do |id|
				log('cur', "walk #{id}")
				walk_to(id)
				walk_frames(60)
				frames = walk_frames(900)
				times = frames.map(&:first).sort
				usual = times[times.size / 2]
				late = frames.select { |f| f[0] > [usual * 3, 10].max }
				log('walk', format("map %d, %d events: scripts %.1f ms, one in 20 %.1f, one in 100 %.1f, longest %.1f; late %d of %d, %d freeing memory (to %d ms), %d at the end of a step",
					id, $game_map.events.size, usual, times[times.size * 95 / 100], times[times.size * 99 / 100], times[-1],
					late.size, frames.size, late.count { |f| f[1] > 3 }, frames.map { |f| f[1] }.max, late.count { |f| f[2] }))
				log('cur', "walk sprites #{id}")
				walk_sprites
				log('cur', "walk calls #{id}")
				walk_calls(270)
			end
		ensure
			$qa_dir = nil
		end
	end
end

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
			all.sort_by { |_, v| -v }[0, 45].each { |k, v| log('speed', format('  %5.1f%%  %s', 100.0 * v / n, k)) }
			log('speed', 'the line itself:')
			own.sort_by { |_, v| -v }[0, 30].each { |k, v| log('speed', format('  %5.1f%%  %s', 100.0 * v / n, k)) }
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
# Then the same walk with and without the characters far off the screen
# (retrodex-far-sprites in the preload), in turn, so that a busy computer slows
# both down.
# Then the same walk with every call timed (slower, so only to compare calls):
# what the longest frames were doing.
# And the one that decides, "FAIL" when wrong: how many pieces of pictures are
# copied in one frame, walking in the four directions, also on the widest map.
# Each copy costs little here and much on a phone: Xenoverse drew all of the
# ground at once every few steps, 0.1 s on Nello's phone, and the times of the
# simulator did not show it. A count is the same on every computer.
# Where the ground is in perspective, also whether it is drawn right.
module QA
	class << self
		# [0, n] and not first(n): some games (Sevii Islands, This Gym of Mine) write Array#first again.
		def walk_maps
			most = map_ids.sort_by { |i| -load_data(format('Data/Map%03d.rxdata', i)).events.size }[0, 3]
			[$game_map.map_id, *most].uniq
		end

		# More copies in a frame than this are seen as a jerk on a phone.
		COPIES = 1000

		def walk_widest
			map_ids.max_by { |i| m = load_data(format('Data/Map%03d.rxdata', i)); m.width * m.height }
		end

		# The maps next to this one: one that comes into view while walking has its
		# ground drawn for the first time, all of it, which is not this map's
		# ground drawn again. Those frames are told apart.
		def walk_near
			$MapFactory && $MapFactory.respond_to?(:maps) ? $MapFactory.maps.compact.map(&:map_id) : []
		end

		def walk_copies
			unless @counts_copies
				@counts_copies = true
				Bitmap.prepend(Module.new do
					def blt(*a); $qa_copy&.call; super; end
					def stretch_blt(*a); $qa_copy&.call; super; end
				end)
			end
			copies, frames, from, ground, near, joined = 0, [], Hash.new(0), [], [], []
			[4, 6, 2, 8].each do |dir|
				walk_to($game_map.map_id)
				walk_frames(30, dir)
				$qa_copy = lambda do
					copies += 1
					from[caller_locations(2, 8).reject { |l| l.path =~ /win32_wrap|preload/ }.map { |l| "#{File.basename(l.path)} #{l.label}" }[0, 2].join(' < ')] += 1
				end
				walk_frames(200, dir) do |start|
					next (copies = 0; from.clear; near = walk_near) if start
					next joined << copies if (walk_near - near).any?
					frames << [copies, dir, copies > COPIES ? from.max_by(&:last) : nil]
				end
				$qa_copy = nil
				ground << walk_ground
			end
			most, dir, whose = frames.max_by { |f| f[0] }
			many = frames.count { |c, _| c > COPIES }
			log('walk', format('%scopies on map %d (%dx%d): %d a frame, the most %d (direction %d), over %d in %d of %d frames',
				many > 0 ? 'FAIL ' : '', $game_map.map_id, $game_map.width, $game_map.height,
				frames.sum { |f| f[0] } / frames.size, most, dir, COPIES, many, frames.size))
			log('walk', "copies from #{whose[0]}: #{whose[1]}") if whose
			log('walk', "copies on map #{$game_map.map_id}, a map next to it drawn for the first time: #{joined.size} times, the most #{joined.max}") if joined.any?
			ground.compact!
			return if ground.empty?
			tiles, wrong, holes = ground.transpose.map(&:sum)
			log('walk', format('%scopies on map %d, ground in perspective: %d tiles looked at, %d not as the game draws them, %d places in view with no tile yet',
				tiles == 0 || wrong + holes > 0 ? 'FAIL ' : '', $game_map.map_id, tiles, wrong, holes))
		ensure
			$qa_copy = nil
		end

		# Insurgence's ground in perspective (RetrodexHM7) is drawn a tile at a
		# time: each tile against the game's own helper, pixel by pixel, and
		# whether one in view is missing. Told in numbers, as the log is public.
		def walk_ground
			return unless defined?(RetrodexHM7::Square)
			view = ObjectSpace.each_object(RetrodexHM7::View).find do |v|
				strips = v.instance_variable_get(:@strips)
				strips[0] && !strips[0].disposed? && strips[0].visible
			end
			return unless view
			ground = view.instance_variable_get(:@ground)
			helper = ground.instance_variable_get(:@tiles)
			data = ground.instance_variable_get(:@map).data
			high = ground.instance_variable_get(:@map).height
			tiles = wrong = 0
			squares = ground.instance_variable_get(:@squares).values
			squares.each do |square|
				b = square.bitmap
				right = Bitmap.new(b.width, b.height)
				done = []
				square.done.each_with_index do |bits, j|
					(b.width / 32).times do |i|
						next if bits[i] == 0
						x, y = square.cx * (b.width / 32) + i, square.cy * (b.width / 32) + j
						y %= high if ground.instance_variable_get(:@loop_y)
						next if x >= data.xsize || y >= data.ysize
						3.times { |k| (id = data[x, y, k]) && id > 0 && helper.bltTile(right, i * 32, j * 32, id) }
						done << [i, j]
					end
				end
				was, now = right.raw_data.b, b.raw_data.b
				right.dispose
				tiles += done.size
				wrong += done.count do |i, j|
					32.times.any? do |row|
						at = ((j * 32 + row) * b.width + i * 32) * 4
						one, two = was.byteslice(at, 128), now.byteslice(at, 128)
						one != two && one.unpack('C*').each_slice(4).zip(two.unpack('C*').each_slice(4)).any? do |p, q|
							(p[3] > 0 || q[3] > 0) && p.zip(q).any? { |m, n| (m - n).abs > 3 }
						end
					end
				end
			end
			holes = view.instance_variable_get(:@strips).select(&:visible).sum do |s|
				square = squares.find { |q| q.bitmap.equal?(s.bitmap) }
				next 1 unless square
				from = [(s.ox - s.x / s.zoom_x).floor, 0].max.div(32)
				to = [(s.ox + (Graphics.width - s.x) / s.zoom_x).ceil - 1, s.bitmap.width - 1].min.div(32)
				rows = s.src_rect.y.div(32)..(s.src_rect.y + s.src_rect.height - 1).div(32)
				rows.sum { |j| (from..to).count { |i| square.done[j][i] == 0 } }
			end
			[tiles, wrong, holes]
		end

		def walk_to(id)
			map = load_data(format('Data/Map%03d.rxdata', id))
			$game_temp.player_new_map_id = id
			$game_temp.player_new_x = map.width / 2
			$game_temp.player_new_y = map.height / 2
			$game_temp.player_new_direction = 2
			$scene.transfer_player
			# Insurgence makes it when its map starts.
			$scene.instance_variable_set(:@soar_window, Window_Soar_HUD.new) if defined?(Window_Soar_HUD)
			$game_temp.transition_processing = false
			Graphics.transition(0)
		end

		# Each frame: [ms of the scripts, ms freeing memory, end of a step?]
		# dir: one direction all along, or left and right in turn.
		def walk_frames(count, dir = nil)
			$game_player.instance_variable_set(:@through, true)
			frames = Array.new(count)
			count.times do |i|
				$qa_dir = dir || ((i / 90).even? ? 4 : 6)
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

		def walk_sprites
			times = { false => [], true => [] }
			6.times do |i|
				RetrodexFarSprites.instance_variable_set(:@off, i.even?)
				times[i.odd?].concat(walk_frames(180).map(&:first))
			end
			times.each do |skip, list|
				list.sort!
				log('walk', format('  %s: scripts %.1f ms, one in 20 %.1f, one in 100 %.1f',
					skip ? 'far characters left alone' : 'every character updated', *[2, 1.0 / 0.95, 1.0 / 0.99].map { |n| list[(list.size / n).to_i] }))
			end
		ensure
			RetrodexFarSprites.instance_variable_set(:@off, false)
		end

		def walk_calls(count)
			main, stack, totals, kept = Thread.current, [], nil, []
			# Over all the frames: time in the method itself, and how many calls.
			own, calls = Hash.new(0), Hash.new(0)
			tp = TracePoint.new(:call, :c_call, :return, :c_return) do |e|
				next unless totals && Thread.current == main
				if e.event == :call || e.event == :c_call
					stack << [speed_clock, 0]
				elsif (from, inside = stack.pop)
					ms = (speed_clock - from) * 1000
					stack[-1][1] += ms if stack[-1]
					key = [e.defined_class, e.method_id]
					own[key] += ms - inside
					calls[key] += 1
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
			log('walk', '  a frame, in the method itself (slower than in play):')
			own.sort_by { |_, v| -v }[0, 30].each do |k, v|
				log('walk', format('    %6.2f ms %7.1f calls  %s#%s', v / count, calls[k].to_f / count, *k))
			end
			frames.each_index.sort_by { |i| -frames[i][0] }[0, 2].each do |i|
				log('walk', format('  frame %d: %.1f ms, memory %d ms%s', i, *frames[i][0, 2], frames[i][2] ? ', end of a step' : ''))
				kept[i].sort_by { |_, v| -v }[0, 14].each { |k, v| log('walk', format('    %6.1f ms  %s', v, k)) }
			end
		end

		def part_walk
			setup_game
			# Uranium takes a game without this for one of an old version, and starts it over at every frame.
			Object.class_eval { def pbConvertDex(*a); end }
			$game_switches[NEW_VERSION_SWITCH] = true if defined?(NEW_VERSION_SWITCH)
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
			[*walk_maps, walk_widest].uniq.each do |id|
				log('cur', "walk copies #{id}")
				walk_to(id)
				walk_copies
			end
		ensure
			$qa_dir = nil
		end
	end
end

# Pictures a second in a wild battle ("battle", battle.txt), as fast as they
# come: the game's battle with the preload's lighter shadows, then drawing
# them as the game did, then the first again. The simulator draws without a
# GPU, so compare the rounds with each other, not with a phone.
module QA
	class << self
		def battle_round(name, light)
			RetrodexLeanShadow.off = !light if defined?(RetrodexLeanShadow)
			times, copies = [], 0
			$qa_frame = ->(t) { times << t }
			$qa_copy = -> { copies += 1 }
			tag = "battle_#{name}"
			drive(tag, 'CC..CC.B', 900, loop: true, every: 300, step: 8) { wild((CFG[:wild] || [:PIKACHU])[0], 12) }
			$qa_frame = $qa_copy = nil
			# Not the way in and the first pictures loaded.
			gaps = times.each_cons(2).map { |a, b| (b - a) * 1000 }.drop(120)
			return log('battle', "#{name}: only #{times.size} pictures") if gaps.size < 100
			sorted = gaps.sort
			log('battle', format('%s: %.1f pictures a second; a picture %.1f ms, half under %.1f, one in 20 over %.1f; %d copies each (%d pictures)',
				name, 1000.0 * gaps.size / gaps.sum, gaps.sum / gaps.size, sorted[sorted.size / 2], sorted[sorted.size * 95 / 100], copies / times.size, gaps.size))
		end

		# The same leaning shadow drawn as the game did and by the preload: the
		# two pictures have to be the same, pixel by pixel.
		def battle_shadow
			return log('battle', 'shadow: no Sprite#skew here') unless defined?(RetrodexLeanShadow) && Sprite.method_defined?(:skew)
			from = Bitmap.new(192, 192)
			(0...192).step(6) { |y| (0...192).step(8) { |x| from.fill_rect(x, y, 5, 4, Color.new(x, y, (x * y) % 256, 255)) } }
			[60, 74, 82].each do |angle|
				was, now = [true, false].map do |off|
					RetrodexLeanShadow.off = off
					sprite = Sprite.new
					sprite.bitmap = from
					sprite.skew(angle)
					data = [sprite.bitmap.width, sprite.bitmap.height, sprite.bitmap.raw_data]
					sprite.dispose
					data
				end
				log('battle', "shadow at #{angle}: #{was == now ? 'same picture' : 'FAIL different picture'}#{' (empty)' if was[2].to_s.b.delete("\0").empty?}")
			end
		ensure
			RetrodexLeanShadow.off = nil if defined?(RetrodexLeanShadow)
		end

		def part_battle
			setup_game
			battle_shadow
			hook_input
			no_save
			class << Graphics
				alias_method :qa_update3, :qa_update
				def qa_update(*a)
					r = qa_update3(*a)
					$qa_frame&.call(QA.speed_clock)
					r
				end
			end
			Bitmap.prepend(Module.new do
				def blt(*a); $qa_copy&.call; super; end
				def stretch_blt(*a); $qa_copy&.call; super; end
			end)
			base = Graphics.frame_rate
			Graphics.frame_rate = 240
			Graphics.define_singleton_method(:frame_rate) { base }
			Graphics.define_singleton_method(:frame_rate=) { |v| base = v }
			$qa_tour = true
			tour_map(CFG[:bmap] || 5)
			[['light', true], ['as the game', false], ['light again', true]].each do |name, light|
				party
				battle_round(name, light)
			end
		ensure
			RetrodexLeanShadow.off = nil if defined?(RetrodexLeanShadow)
		end
	end
end

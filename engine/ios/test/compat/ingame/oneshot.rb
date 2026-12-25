# OneShot: The Pancake Episode. Not a Pokemon game: its own map tour, play and
# saving parts take the place of the Essentials ones. The test runs inside the
# game's map loop and goes on one frame at a time (step). Every check is a line
# of gsave.txt ending in ok or FAIL (qa_ios.sh and ios_game.sh look there). The
# logs hold numbers and file names, never the game's texts.
module QA
	# Map 52 is left out: no event leads there, and the zip lacks one of its pictures.
	MAPS = [1, 53, 6, 9]
	OS_SAVE = File.join(RetrodexOneShot.save_folder, 'save.rxdata')
	WANT = File.join(DIR, 'gsave-want.txt')
	FRESH = ((CFG[:parts] || []) & %i[maps play]).any?
	if FRESH
		# From the start of the story.
		[OS_SAVE, WANT].each { |f| File.delete(f) if File.exist?(f) }
	end

	# Only the test presses buttons: nor the simulator's A, nor a finger.
	module OneShotKeys
		%i[press? trigger? repeat?].each do |m|
			define_method(m) { |k, *| QA.pressed?(k, m) }
		end
		%i[dir4 dir8].each { |m| define_method(m) { |*| 0 } }
	end
	Input.singleton_class.prepend(OneShotKeys)

	class << self
		def pressed?(key, how)
			@key == key && (@fresh || how == :press?) ? true : false
		end

		def check(what, good, more = nil)
			log('gsave', "#{what}: #{more} #{good ? 'ok' : 'FAIL'}")
			good
		end

		# The title first (its picture and texts), then the map.
		def hook
			return if $qa_started || $scene.nil?
			if $scene.is_a?(Scene_Title)
				@title = (@title || 0) + 1
				return if @title != 90
				setup_game
				check('title drawn', true)
				shot('title')
				$scene.command_continue
			elsif $scene.is_a?(Scene_Map) && $scene.instance_variable_get(:@blackfade)
				# A start with a save: the game loads it from an event, which
				# makes another map scene. First it ends by itself.
				@quiet = $game_system.map_interpreter.running? || $game_temp.player_transferring ? 0 : (@quiet || 0) + 1
				@waited = (@waited || 0) + 1
				hook0 if @title || @quiet > 30 || @waited > 900
			end
		rescue StandardError => e
			check('title', false, err(e))
			$scene = Scene_Map.new
		end

		# One start of the game that ends as when the player goes back to the
		# Library: the engine raises SystemExit from Graphics.update.
		alias_method :main0, :main
		def main
			(CFG[:parts] || []) == [:gclose] ? part_gclose : main0
		end

		def setup_game
			dir = File.join(OUT, 'shots')
			Dir.mkdir(dir) unless File.directory?(dir)
			RetrodexSaveCheck.define_singleton_method(:show) { lambda { |text, *| QA.log('errors', "#{$qa_where} MSG #{text}") } }
			RetrodexKeysPage.define_singleton_method(:show) { |*| QA.log('play', 'controls page') } if defined?(RetrodexKeysPage)
			Object.class_eval { def print(*a); QA.log('errors', "#{$qa_where} PRINT #{a.join(' ')[0, 300]}"); end }
		end

		def step(n = 1, key = nil)
			n.times do |i|
				@key = key
				@fresh = i == 0
				Graphics.qa_update
				Input.update
				$scene.update
				raise "the scene changed to #{$scene.class}" unless $scene.is_a?(Scene_Map)
				RetrodexOneShot.autosave
			end
		ensure
			@key = nil
		end

		def press(name, wait = 25)
			step(2, Input.const_get(name))
			step(wait)
		end

		def busy?
			$game_system.map_interpreter.running? || $game_temp.player_transferring || $game_temp.message_window_showing ||
				%i[@ed_message @doc_message @desktop_message @credits_message].any? { |w| part(w).visible }
		end

		def part(name)
			$scene.instance_variable_get(name)
		end

		# Lets the events go on, pressing A at the messages. Answers the frames, nil = too long.
		def settle(limit = 7200)
			quiet = 0
			(0...limit).each do |i|
				step(1, i % 8 == 0 && busy? ? Input::ACTION : nil)
				quiet = busy? ? 0 : quiet + 1
				return i if quiet > 20
			end
			nil
		end

		def go_to_map(id, x, y)
			$game_temp.player_new_map_id = id
			$game_temp.player_new_x = x
			$game_temp.player_new_y = y
			$game_temp.player_new_direction = 2
			$game_temp.player_transferring = true
			step(5)
		end

		def frames(n)
			step(n)
		end

		# ---- every map ----
		def part_maps
			setup_game
			Interpreter.class_eval do
				alias_method :qa_iupdate, :update
				def update; $qa_tour ? nil : qa_iupdate; end
			end
			$qa_tour = true
			MAPS.select { |id| id >= (CFG[:from] || 0) }.each do |id|
				$qa_where = format('Map%03d', id)
				log('cur', id)
				begin
					tour_map(id)
				rescue Exception => e
					log('errors', "#{$qa_where} EXC #{err(e)}")
					check($qa_where, false, err(e))
				end
			end
		end

		def tour_map(id)
			m = load_data(format('Data/Map%03d.rxdata', id))
			points = m.events.values.map { |e| [e.x, e.y] }.uniq
			points = [[m.width / 2, m.height / 2]] if points.empty?
			go_to_map(id, *points.first)
			bad = {}
			seen = {}
			points.each_with_index do |(x, y), i|
				$game_player.moveto(x, y)
				step(4)
				shot(format('%04d_%d', id, i)) if i < 3
				part(:@spriteset).instance_variable_get(:@character_sprites).each do |sp|
					c = sp.character
					next if !c.respond_to?(:id) || c.character_name.to_s == '' || seen[c.id]
					seen[c.id] = true
					wrong = sprite_state(sp.instance_variable_get(:@sprite))
					bad[c.id] = "#{c.character_name} #{wrong}" if wrong
				end
			end
			# Some pictures of events are empty on purpose: noted, not a failure.
			bad.each { |ev, text| log('sprites', "#{$qa_where} ev#{ev}\t#{text}") }
			log('maps', "#{id}\t#{m.width}x#{m.height}\tpoints #{points.length} sprites #{seen.length} empty #{bad.length}")
			check("map #{id}", $game_map.map_id == id, "#{points.length} points")
		end

		# ---- the beginning of the story, the menus, a piece of the recipe ----
		def part_play
			setup_game
			$qa_where = 'intro'
			log('cur', 'intro')
			n = settle(20_000)
			check('introduction', n && $game_map.map_id != $data_system.start_map_id, "map #{$game_map.map_id}, #{n.inspect} frames")
			shot('intro_end')
			%i[menu_travel menu_notes menu_settings items skip_text recipe].each do |name|
				$qa_where = name.to_s
				log('cur', name)
				begin
					send(name)
				rescue Exception => e
					check(name, false, err(e))
				end
				settle(1200)
			end
		end

		def open_menu(right)
			press(:MENU)
			check('menu', part(:@menu).visible)
			right.times { press(:RIGHT, 4) }
			press(:ACTION, 45)
		end

		def menu_travel
			open_menu(0)
			shot('travel')
			if $game_fasttravel.enabled?
				check('travel', part(:@fast_travel).visible, 'list')
				press(:CANCEL, 45)
				check('travel closed', !part(:@fast_travel).visible)
			else
				check('travel', part(:@ed_message).visible, 'not available here, message')
				settle(1200)
				# The message gives the menu back.
				check('menu again', part(:@menu).visible && part(:@menu).active)
				press(:CANCEL, 45)
			end
			check('menu closed', !part(:@menu).visible)
		end

		def menu_notes
			open_menu(1)
			pages = 0
			while busy? && pages < 12
				pages += 1
				shot("notes_#{pages}")
				press(:ACTION, 45)
			end
			check('instructions', pages > 1 && !busy?, "#{pages} pages")
		end

		def menu_settings
			open_menu(2)
			w = part(:@window_settings)
			check('settings', w.visible)
			seen = []
			12.times { seen << w.instance_variable_get(:@index); press(:DOWN, 4) }
			check('settings rows', (seen & RetrodexOneShot.hidden).empty? && seen.uniq.length > 4, seen.uniq.sort.inspect)
			shot('settings')
			press(:CANCEL, 60)
			check('settings closed', !w.visible)
		end

		def items
			press(:ITEMS)
			w = part(:@item_menu)
			check('inventory', w.visible, "#{w.instance_variable_get(:@item_max)} items")
			shot('items')
			press(:CANCEL, 45)
			check('inventory closed', !w.visible)
		end

		# R at the messages, when turned on in the settings (switch 253). Closed
		# without A: only R can do it. Off, R does nothing.
		def skip_text
			old = $game_switches[253]
			times = [false, true].map do |on|
				$game_switches[253] = on
				$game_temp.message_text = 'QA test'
				$game_temp.message_window_showing = true
				n = (0...240).find { step(1, Input::R); !$game_temp.message_window_showing }
				settle(600)
				n
			end
			check('R skips the text', times[0].nil? && times[1], "off #{times[0].inspect}, on #{times[1].inspect}")
		ensure
			$game_switches[253] = old
		end

		def state
			[(1..500).count { |i| $game_switches[i] == true }, $game_self_switches.instance_variable_get(:@data).count { |_, v| v },
				(1..100).sum { |i| $game_party.item_number(i) }]
		end

		# An event that does nothing on the page it is at.
		def empty_event?(e)
			list = e.instance_variable_get(:@list)
			e.instance_variable_get(:@erased) || list.nil? || list.length < 2
		end

		# Every event that answers to A: where the introduction ends, then in the kitchen (map 6).
		def recipe
			first = before = state
			talked = 0
			2.times do |round|
				go_to_map(6, 30, 33) if round == 1 && $game_map.map_id != 6
				settle
				$game_map.events.values.each do |e|
					next if $game_map.events[e.id] != e || e.trigger != 0 || empty_event?(e)
					spot = [[0, 1, 8], [-1, 0, 6], [1, 0, 4], [0, -1, 2]].find { |dx, dy, d| $game_map.passable?(e.x + dx, e.y + dy, d) }
					next unless spot
					$game_player.moveto(e.x + spot[0], e.y + spot[1])
					$game_player.instance_variable_set(:@direction, spot[2])
					step(3)
					press(:ACTION, 2)
					talked += 1 if busy?
					return check('recipe', false, "event #{e.id} does not end") unless settle
				end
				log('play', "#{before.inspect} -> #{state.inspect}")
				before = state
			end
			shot('recipe')
			check('recipe', talked > 3 && state != first, "#{talked} events, switches/self switches/items #{first.inspect} -> #{state.inspect}")
		end

		# ---- saving ----
		def here
			[$game_map.map_id, $game_player.x, $game_player.y, $game_oneshot.instance_variable_get(:@retrodex_id), $game_party.instance_variable_get(:@items).to_a.sort].inspect
		end

		# Moves by one free tile: a save that is not the last automatic one.
		def move_a_little
			p = $game_player
			spot = [[1, 0, 6], [-1, 0, 4], [0, 1, 2], [0, -1, 8]].find { |_, _, d| p.passable?(p.x, p.y, d) }
			if spot
				p.moveto(p.x + spot[0], p.y + spot[1])
			else
				# Closed in (after the tour, map 9 has no free tile): to the kitchen.
				go_to_map(6, 1, 1)
				tiles = (0...$game_map.width).to_a.product((0...$game_map.height).to_a)
				free = tiles.find { |x, y| [2, 4, 6, 8].all? { |d| p.passable?(x, y, d) } }
				free ? p.moveto(*free) : check('moved', false)
			end
			step(3)
		end

		def read_save
			all = []
			File.open(OS_SAVE, 'rb') { |f| all << Marshal.load(f) until f.eof? }
			all
		end

		def part_gsave
			setup_game
			check('in the game', settle && $game_map.map_id != $data_system.start_map_id, here)
			move_a_little
			TOPLEVEL_BINDING.receiver.send(:save)
			check('save.rxdata', File.exist?(OS_SAVE), File.size?(OS_SAVE).inspect)
			all = read_save
			player = all.find { |o| o.is_a?(Game_Player) }
			check('read back', player && [player.x, player.y] == [$game_player.x, $game_player.y], "#{all.length} objects")
			id = all.last.instance_variable_get(:@id)
			check('number of the playthrough', id && id == $game_oneshot.instance_variable_get(:@retrodex_id))
			check('nothing left half written', Dir.glob("#{OS_SAVE}*").length == 1)
			File.write(WANT, here)
		rescue StandardError => e
			check('gsave', false, err(e))
		end

		def compare(what)
			check('events end', settle)
			want = File.read(WANT)
			check(what, here == want, "#{here}, expected #{want}")
		end

		def part_gsave2
			setup_game
			compare('second start')
		rescue StandardError => e
			check('gsave2', false, err(e))
		end

		# First start: moves and closes. Nobody saves: the game does, in at_exit.
		# Second start, on iPhone in the same Ruby: the save is there, and what
		# the preload changes in the engine works again.
		def part_gclose
			setup_game
			unless File.exist?(File.join(DIR, 'gclose.txt'))
				settle
				move_a_little
				File.write(WANT, here)
				File.write(File.join(DIR, 'gclose.txt'), File.mtime(OS_SAVE).to_f.to_s)
				log('gsave', "closing at #{here}")
				raise SystemExit
			end
			old = File.read(File.join(DIR, 'gclose.txt')).to_f
			File.delete(File.join(DIR, 'gclose.txt'))
			compare('start after closing')
			check('saved while closing', File.mtime(OS_SAVE).to_f > old)
			b = Bitmap.new(200, 32)
			b.draw_text(0, 0, 200, 32, tr('Start'))
			check('translated text drawn', (0...200).step(2).any? { |x| (0...32).any? { |y| b.get_pixel(x, y).alpha > 0 } })
			b.dispose
			Audio.sfx_volume = 40
			check('sound volume', Audio.sfx_volume == 40 && Audio.method(:se_play).source_location, 'changed by the preload')
			Audio.sfx_volume = 100
			shot('after_closing')
		rescue StandardError => e
			check('gclose', false, err(e))
		end
	end
end

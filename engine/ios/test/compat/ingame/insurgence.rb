# Insurgence: no question while its scripts load.
module QA
	class << self
		# the maps are inside Game.rgssad: Dir.children does not see them
		def map_ids
			(1..832).to_a
		end
		alias_method :setup0, :setup_game
		# the items' list too: File.exist? does not see it, and the Bag needs it
		def setup_game
			$ItemData ||= readItemList('Data/items.dat')
			setup0
		end

		# Speed of the flight (map 676) against a town (map 152), with the
		# events running: they are what made it slow. Moves up while it measures.
		# fps never goes above the game's own 40; "scripts" is the time of a frame
		# without drawing. Results in flight.txt.
		def part_flight
			setup_game
			$qa_tour = false
			# No encounter while it measures, and the arrow up held as a player does.
			Object.class_eval do
				alias_method :qa_wild, :pbWildBattle
				def pbWildBattle(*a); $qa_flight ? QA.log('flight', "encounter #{a.inspect}") : qa_wild(*a); end
			end
			Input.singleton_class.prepend(Module.new do
				%i[dir4 dir8].each { |m| define_method(m) { $qa_up ? 8 : super() } }
			end)
			$qa_flight = true
			# Scene_Map#main makes it, and that is not running here.
			$scene.instance_variable_set(:@soar_window, Window_Soar_HUD.new)
			3.times { $Trainer.party << PokeBattle_Pokemon.new(PBSpecies::GYARADOS, 60, $Trainer) } if $Trainer.party.empty?
			[[152, 50, 33, 0], [676, 101, 140, 13]].each do |id, x, y, look|
				log('cur', "flight #{id}")
				pbChangePlayer(look)
				$game_temp.player_new_map_id = id
				$game_temp.player_new_x = x
				$game_temp.player_new_y = y
				$game_temp.player_new_direction = 8
				$scene.transfer_player
				$game_temp.transition_processing = false
				Graphics.transition(0)
				flight_frames(60, false)
				[false, true].each do |go|
					from = [$game_player.x, $game_player.y]
					scripts, all = flight_frames(CFG[:ff] || 200, go)
					log('flight', format("map %d\t%s\tfps %.1f\tscripts %.1f ms\t%p -> %p", $game_map.map_id, go ? 'moving' : 'still', 1 / all, scripts * 1000, from, [$game_player.x, $game_player.y]))
				end
				shot("flight_#{id}")
			end
		ensure
			$qa_flight = $qa_up = false
			$qa_tour = true
		end

		def flight_frames(count, go)
			clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
			start = clock.call
			scripts = 0
			$qa_up = go
			count.times do
				Graphics.qa_update
				Input.update
				t = clock.call
				$scene.update
				scripts += clock.call - t
			end
			$qa_up = false
			[scripts / count, (clock.call - start) / count]
		end
	end
end

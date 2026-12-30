# Pokemon Infinite Fusion: a new game made by the trials has not gone through
# the game's own start, which prepares the list of the drawings chosen for each
# fusion, and its Pokedex opens only once a Pokemon was met (a player gets it
# after the first one). The trials also start while the first film is on: its
# black picture stayed over every map.
# part_gsave saves; part_gsave2 (a new start) reads the file again. Results in
# gsave.txt.
module QA
	class << self
		alias_method :setup_fusions, :setup_game
		def setup_game
			ObjectSpace.each_object(Sprite) { |s| s.dispose if !s.disposed? && s.viewport.nil? }
			setup_fusions
			initialize_alt_sprite_substitutions
			%i[BULBASAUR PIKACHU GYARADOS].each { |s| $Trainer.pokedex.register(s); $Trainer.pokedex.set_owned(s) }
		end

		def saved_slot; File.join(DIR, 'gsave-slot.txt'); end

		def part_gsave
			setup_game
			$Trainer.money = 12_345
			slot = SaveData::MANUAL_SLOTS[0]
			ok = Game.save(slot, safe: true)
			f = SaveData.get_full_path(slot)
			File.write(saved_slot, slot)
			log('gsave', "Game.save: #{ok.inspect} #{File.basename(f)} #{File.exist?(f) ? File.size(f) : 'missing'} #{ok && File.exist?(f) ? 'ok' : 'FAIL'}")
		rescue StandardError => e
			log('gsave', "FAIL error: #{err(e)}")
		end

		def part_gsave2
			slot = File.read(saved_slot)
			money = SaveData.read_from_file(SaveData.get_full_path(slot))[:player].money
			log('gsave', "second start: money #{money}, newest #{SaveData.get_newest_save_slot} #{money == 12_345 && SaveData.get_newest_save_slot == slot ? 'ok' : 'FAIL'}")
		rescue StandardError => e
			log('gsave', "second start: FAIL error: #{err(e)}")
		end
	end
end

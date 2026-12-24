# Pokemon Copper 2.0 (Essentials 21.1): saving with the game's own Game.save,
# (SaveData.save_to_file, which Game.save calls; the error is shown), then reading it back after a new start (gsave.txt).
module QA
	class << self
		def part_gsave
			setup_game
			path = SaveData::FILE_PATH
			log('gsave', "save file: #{path} (exists before: #{File.exist?(path)})")
			$player.money += 7
			want = $player.money
			log('gsave', "folder exists: #{File.directory?(File.dirname(path))}, $stats: #{$stats.class}, $game_system: #{$game_system.class}")
			ok = begin
				SaveData.save_to_file(path)
				true
			rescue Exception => e
				log('gsave', "FAIL save_to_file: #{err(e)}")
				false
			end
			size = File.exist?(path) ? File.size(path) : nil
			log('gsave', "Game.save: #{ok.inspect}, size #{size.inspect} #{ok && size.to_i > 0 ? 'ok' : 'FAIL'}")
			File.write(File.join(DIR, 'gsave-money.txt'), "#{path}\t#{want}")
		rescue StandardError => e
			log('gsave', "FAIL error: #{err(e)}")
		end

		# Second start: the save the game reads has the money of the first one.
		def part_gsave2
			path, want = File.read(File.join(DIR, 'gsave-money.txt')).split("\t")
			data = SaveData.read_from_file(path)
			money = data[:player].money rescue nil
			log('gsave', "second start: money #{money.inspect}, expected #{want} #{money.to_s == want ? 'ok' : 'FAIL'}")
		rescue StandardError => e
			log('gsave', "second start: FAIL error: #{err(e)}")
		end
	end
end

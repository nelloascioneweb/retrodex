# Pokemon Copper 2.0 (Essentials 21.1, plugin Auto Multi Save): saving in the
# game's first slot ("File A" in System.data_directory), then reading the newest
# slot back after a new start (gsave.txt).
module QA
	class << self
		def part_gsave
			setup_game
			path = SaveData.get_full_path('File A')
			log('gsave', "save file: #{path} (exists before: #{File.exist?(path)})")
			$player.money += 7
			want = $player.money
			ok = Game.save('File A')
			size = File.exist?(path) ? File.size(path) : nil
			log('gsave', "Game.save('File A'): #{ok.inspect}, size #{size.inspect} #{ok && size.to_i > 0 ? 'ok' : 'FAIL'}")
			File.write(File.join(DIR, 'gsave-money.txt'), want.to_s)
		rescue StandardError => e
			log('gsave', "FAIL error: #{err(e)}")
		end

		# Second start: the newest slot is File A, with the money of the first start.
		def part_gsave2
			want = File.read(File.join(DIR, 'gsave-money.txt')).strip
			slot = SaveData.get_newest_save_slot
			data = SaveData.read_from_file(SaveData.get_full_path(slot))
			money = data[:player].money rescue nil
			log('gsave', "second start: slot #{slot.inspect} #{slot == 'File A' ? 'ok' : 'FAIL'}, money #{money.inspect}, expected #{want} #{money.to_s == want ? 'ok' : 'FAIL'}")
		rescue StandardError => e
			log('gsave', "second start: FAIL error: #{err(e)}")
		end
	end
end

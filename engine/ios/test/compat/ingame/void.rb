# Pokemon Void Redux 1.0.0 (Essentials 21.1): none of the official species is in
# the game, so the play part uses its own ones. Saving: the plugin Save Slots
# keeps three files (Game.rxdata, Game_2.rxdata, Game_3.rxdata) and the number of
# the last one in SaveSlot.txt; the check saves in the second and reads it back
# after a new start (gsave.txt).
module QA
	VOID_SPECIES = { MAGIKARP: :TAMATOO, GYARADOS: :TERRADUA }
	VOID_PARTY = [[:TERRATLUS, :EARTHQUAKE], [:RIHNIHILATE, :MEGAHORN], [:BOARGER, :PLAYROUGH]]
	class << self
		if method_defined?(:make)
			alias_method :void_make, :make
			def make(s, l); void_make(VOID_SPECIES[s] || s, l); end
			alias_method :void_sp, :sp
			def sp(s); void_sp(VOID_SPECIES[s] || s); end
			def party
				trainer.party.clear
				8.times { |i| trainer.badges[i] = true }  # without badges they do not obey
				@rot = (@rot || 0) + 1
				VOID_PARTY.rotate(@rot).each do |s, m|
					x = make(s, 100)
					x.moves[0] = Pokemon::Move.new(m)
					x.calc_stats
					trainer.party << x
				end
			end
			# The usual keys for a trainer's battle end up in the Bag, on "Use on which
			# Pokemon?", and stay there: only the confirm key.
			alias_method :void_drive, :drive
			def drive(tag, seq, limit, o = {}, &b)
				seq = 'C....' if o[:loop]
				limit = 9000 if tag.start_with?('trainer_')
				void_drive(tag, seq, limit, o, &b)
			end
		end

		def part_gsave
			setup_game
			VoidSaveSlots.select(2)
			path = SaveData::FILE_PATH
			log('gsave', "save file: #{path} (exists before: #{File.exist?(path)}) #{File.basename(path) == 'Game_2.rxdata' ? 'ok' : 'FAIL'}")
			$player.money += 7
			want = $player.money
			ok = Game.save
			size = File.exist?(path) ? File.size(path) : nil
			log('gsave', "Game.save: #{ok.inspect}, size #{size.inspect} #{ok && size.to_i > 0 ? 'ok' : 'FAIL'}")
			File.write(File.join(DIR, 'gsave-money.txt'), want.to_s)
		rescue StandardError => e
			log('gsave', "FAIL error: #{err(e)}")
		end

		# Second start: the game goes back to the second file, with the money of the first start.
		def part_gsave2
			want = File.read(File.join(DIR, 'gsave-money.txt')).strip
			slot = VoidSaveSlots.last_used
			data = SaveData.read_from_file(VoidSaveSlots.path_for(slot))
			money = data[:player].money rescue nil
			log('gsave', "second start: file #{slot.inspect} #{slot == 2 ? 'ok' : 'FAIL'}, money #{money.inspect}, expected #{want} #{money.to_s == want ? 'ok' : 'FAIL'}")
			log('gsave', "second start: #{VoidSaveSlots.summary(slot)}")
		rescue StandardError => e
			log('gsave', "second start: FAIL error: #{err(e)}")
		end
	end
end

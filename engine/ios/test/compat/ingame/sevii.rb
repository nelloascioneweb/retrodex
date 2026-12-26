# HGSS: Sevii Islands. The game saves in one file, Game.rxdata, whose name
# comes from RTP.getSaveFileName. part_gsave saves; part_gsave2 (a new start)
# reads the file again. Results in gsave.txt.
module QA
	class << self
		def sevii_save; RTP.getSaveFileName('Game.rxdata'); end

		def part_gsave
			setup_game
			$Trainer.money = 12_345
			ok = pbSave
			f = sevii_save
			log('gsave', "pbSave: #{ok.inspect} #{f} #{File.exist?(f) ? File.size(f) : 'missing'} #{ok && File.exist?(f) ? 'ok' : 'FAIL'}")
			File.write(File.join(DIR, 'gsave-money.txt'), $Trainer.money.to_s)
		rescue StandardError => e
			log('gsave', "FAIL error: #{err(e)}")
		end

		def part_gsave2
			want = File.read(File.join(DIR, 'gsave-money.txt'))
			trainer = File.open(sevii_save, 'rb') { |f| Marshal.load(f) }
			log('gsave', "second start: money #{trainer.money}, expected #{want} #{trainer.money.to_s == want ? 'ok' : 'FAIL'}")
		rescue StandardError => e
			log('gsave', "second start: FAIL error: #{err(e)}")
		end
	end
end

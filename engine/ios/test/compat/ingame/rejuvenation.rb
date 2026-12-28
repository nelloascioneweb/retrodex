# Pokemon Rejuvenation 14 (Reborn's framework): its tables are read by other
# threads, and only the title waits for them. Saving goes to Retrodex's folder;
# a second start reads the save back (gsave.txt).
module QA
	class << self
		alias_method :rejuv_setup, :setup_game
		def setup_game
			ThreadLoader.awaitRuntimeData if defined?(ThreadLoader) && ThreadLoader.respond_to?(:awaitRuntimeData)
			rejuv_setup
		end

		def rejuv_save; RTP.getSaveFileName('Game.rxdata'); end

		def part_gsave
			setup_game
			$Trainer.money = 4322
			ok = pbSave
			size = File.size?(rejuv_save)
			log('gsave', "saved: #{ok ? 'yes' : 'no'}, size #{size.inspect} #{ok && size ? 'ok' : 'FAIL'}")
		rescue StandardError => e
			log('gsave', "FAIL error: #{err(e)}")
		end

		def part_gsave2
			trainer = File.open(rejuv_save, 'rb') { |f| Marshal.load(f) }[:Trainer]
			money = trainer.money rescue nil
			log('gsave', "second start: money #{money.inspect} #{money == 4322 ? 'ok' : 'FAIL'}")
		rescue StandardError => e
			log('gsave', "second start: FAIL error: #{err(e)}")
		end
	end
end

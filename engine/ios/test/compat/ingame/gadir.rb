# Gadir Deluxe: asks for the language on a new game, before $scene exists.
$RGSS_SCRIPTS.each { |s| s[3] = s[3].sub("return Kernel.pbShowCommands(nil,commands)", "return 0") if s[3].is_a?(String) && s[3].include?("def pbChooseLanguage") }
module QA
	class << self
		# Saving: the game writes in "Guardar"; a save put next to Game.ini (from
		# the cloud, or chosen by the player) goes to Guardar under the same name,
		# and a different save that was there is kept as NAME.retrodex-N.bak.
		# Results in gsave.txt; part_gsave2 (a new start) checks what stayed.
		def gsave_files
			(Dir.entries('.') + (Dir.exist?('Guardar') ? Dir.entries('Guardar').map { |n| "Guardar/#{n}" } : []))
				.grep(/\.(rxdata|bak)\z/i).reject { |n| n =~ /\AData/i }.sort.map { |n| "#{n} #{File.size(n)}" }
		end

		# The slot the game loads (Load.rb); pbSave with no name is the Battle Frontier only.
		SLOT = "Partida_JessWishes1"

		def part_gsave
			setup_game
			log('gsave', "before: #{gsave_files.inspect}")
			log('gsave', "pbSave: #{pbSave(false, SLOT).inspect}, after: #{gsave_files.inspect}")
			saved = File.exist?("Guardar/#{SLOT}.rxdata") && "#{SLOT}.rxdata"
			log('gsave', "#{saved} matches RetrodexGadir::SAVE: #{(saved.to_s =~ RetrodexGadir::SAVE) ? 'yes' : 'NO (FAIL)'}")
			return log('gsave', 'FAIL no save in Guardar') unless saved
			to = "Guardar/#{saved}"
			first = File.binread(to)
			# 1. The same file next to Game.ini: the copy goes away.
			File.binwrite(saved, first)
			RetrodexGadir.bring_saves(Dir.pwd)
			log('gsave', "same file: #{!File.exist?(saved) && File.binread(to) == first ? 'ok' : 'FAIL'} #{gsave_files.inspect}")
			# 2. A different save next to Game.ini (more money): it takes the slot,
			# the one that was there becomes a .bak.
			$Trainer.money += 1
			want = $Trainer.money
			pbSave(false, SLOT)
			other = File.binread(to)
			File.binwrite(saved, other)
			File.binwrite(to, first)
			RetrodexGadir.bring_saves(Dir.pwd)
			baks = Dir.entries('Guardar').grep(/\A#{Regexp.escape(saved)}\.retrodex-\d+\.bak\z/)
			good = !File.exist?(saved) && File.binread(to) == other && baks.any? { |b| File.binread("Guardar/#{b}") == first }
			log('gsave', "different file: #{good ? 'ok' : 'FAIL'} #{gsave_files.inspect}")
			File.write(File.join(DIR, 'gsave-money.txt'), "#{saved}\t#{want}")
		rescue StandardError => e
			log('gsave', "FAIL error: #{err(e)}")
		end

		# Second start: the save in Guardar is the one that came from Game.ini.
		def part_gsave2
			saved, want = File.read(File.join(DIR, 'gsave-money.txt')).split("\t")
			trainer = File.open("Guardar/#{saved}", 'rb') { |f| Marshal.load(f) }
			money = trainer.respond_to?(:money) ? trainer.money : nil
			log('gsave', "second start: money #{money.inspect}, expected #{want} #{money.to_s == want ? 'ok' : 'FAIL'} #{gsave_files.inspect}")
		rescue StandardError => e
			log('gsave', "second start: FAIL error: #{err(e)}")
		end
	end
end

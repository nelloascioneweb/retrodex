# Gadir Deluxe: asks for the language on a new game, before $scene exists.
$RGSS_SCRIPTS.each { |s| s[3] = s[3].sub("return Kernel.pbShowCommands(nil,commands)", "return 0") if s[3].is_a?(String) && s[3].include?("def pbChooseLanguage") }
module QA
	class << self
		# Saving: the game writes in "Guardar"; a save put next to Game.ini (from
		# the cloud, or chosen by the player) is moved there. Results in gsave.txt.
		def part_gsave
			setup_game
			names = -> { (Dir.entries('.') + (Dir.exist?('Guardar') ? Dir.entries('Guardar').map { |n| "Guardar/#{n}" } : [])).grep(/\.rxdata\z/i).reject { |n| n =~ /\AData/i }.sort }
			log('gsave', "before: #{names.call.inspect}")
			ok = (pbSave rescue (log('gsave', "pbSave: #{err($!)}"); false))
			log('gsave', "pbSave: #{ok.inspect}, after: #{names.call.map { |n| "#{n} #{File.size(n)}" }.inspect}")
			saved = names.call.grep(/\AGuardar\/Partida/i).first
			if saved
				size = File.size(saved)
				copy = File.basename(saved)
				# Only next to Game.ini (from the cloud): it must go back to Guardar.
				File.rename(saved, copy)
				RetrodexGadir.bring_saves(Dir.pwd)
				log('gsave', "moved: next to Game.ini #{File.exist?(copy).inspect}, in Guardar #{File.exist?(saved) && File.size(saved) == size}")
				# The same file in both places: the copy goes away.
				File.binwrite(copy, File.binread(saved))
				RetrodexGadir.bring_saves(Dir.pwd)
				log('gsave', "same copy: next to Game.ini #{File.exist?(copy).inspect}, in Guardar #{File.size(saved) == size}")
			else
				log('gsave', 'no save in Guardar')
			end
		rescue StandardError => e
			log('gsave', "error: #{err(e)}")
		end
	end
end

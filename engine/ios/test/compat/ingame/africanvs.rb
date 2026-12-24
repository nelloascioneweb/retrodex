# Africanvs: asks for the language on a new game, before $scene exists (0 = Spanish).
$RGSS_SCRIPTS.each do |s|
	next unless s.is_a?(Array) && s[3].is_a?(String) && s[3].include?('def pbChooseLanguage')
	s[3] = s[3].sub('return Kernel.pbShowCommands(nil,commands)', 'return 0')
end
module QA
	class << self
		# the battle animations are loaded by the title screen, which the check skips
		if method_defined?(:part_play)
			alias_method :part_play0, :part_play
			def part_play
				$pkmn_animations ||= load_data('Data/PkmnAnimations.rxdata')
				part_play0
			end
		end
		# trainer battles: B and R between the C open and close the fight menu
		if method_defined?(:drive)
			alias_method :drive0, :drive
			def drive(tag, seq, limit, o = {}, &b)
				seq = 'CC..CC.' if tag.to_s.start_with?('trainer_')
				drive0(tag, seq, limit, o, &b)
			end
		end
	end
end

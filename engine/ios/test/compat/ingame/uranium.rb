# Uranium: asks for the language while its scripts load (before $scene).
$RGSS_SCRIPTS.each do |s|
	next unless s.is_a?(Array) && s[3].is_a?(String) && s[3].include?('pbChooseLanguage(true)')
	s[3] = s[3].sub('pbChooseLanguage(true)', '($PokemonSystem.language = 0; pbLoadMessages("Data/" + LANGUAGES[0][1]))')
end
module QA
	# the maps are inside Game.rgssad: Dir.children does not see them
	def self.map_ids; (1..280).to_a - [39, 72, 77, 110, 164, 211, 276, 279] + [999]; end
	class << self
		alias_method :make0, :make if method_defined?(:make)
		def make(s, l)
			s = :GYARADOS if s == :MEWTWO
			s = :ARCHILLES if s == :CHARIZARD
			make0(s, l)
		end
		alias_method :drive0, :drive if method_defined?(:drive)
		# the fight menu slides: a B every 8 keys closed it before the second C
		def drive(tag, seq, limit, o = {}, &b)
			seq = 'C....' if o[:loop]
			drive0(tag, seq, limit, o, &b)
		end
	end
end
class Object
	def pbLoadSpeciesBitmap(s, *a)
		pbLoadPokemonBitmap(PokeBattle_Pokemon.new(s, 20, $Trainer), a[4] ? true : false)
	end
	def pbHatchAnimation(p); pbHatch(p); end
end

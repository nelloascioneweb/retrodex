# Solar Light & Lunar Dark (from the Android check of its thread).
module QA
	class << self
		# The maps are inside Game.rgssad: Data/ has none of them on disk.
		def map_ids
			@solar_ids ||= load_data('Data/MapInfos.rxdata').keys.sort.select do |id|
				begin; load_data(format('Data/Map%03d.rxdata', id)); true; rescue StandardError; false; end
			end
		end
		# Many species do not exist here: a fixed other one takes their place.
		def solar_sp(s)
			return s if s.is_a?(Integer)
			PBSpecies.const_defined?(s) ? PBSpecies.const_get(s) : 1 + s.to_s.sum % PBSpecies.maxValue
		end
		def make(s, l); PokeBattle_Pokemon.new(solar_sp(s), l, $Trainer); end
		def sp(s); solar_sp(s); end
	end
end

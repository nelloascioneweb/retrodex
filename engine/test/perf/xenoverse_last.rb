# QA only (after the harness): the title screen normally loads the achievements
module QA
	class << self
		alias_method :xeno_setup_game, :setup_game
		def setup_game
			xeno_setup_game
			begin
				Achievement.load(true)
			rescue Exception => e
				log('errors', "achievements #{err(e)}")
			end
		end
	end
end

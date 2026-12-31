# Many battles one after the other, for the memory that run.mjs reads meanwhile
# (part "fights" of the round, any game: input "fights" of android-games.yml).
module QA
	class << self
		def part_fights
			setup_game
			hook_input
			no_save
			base = Graphics.frame_rate
			Graphics.frame_rate = 240
			Graphics.define_singleton_method(:frame_rate) { base }
			Graphics.define_singleton_method(:frame_rate=) { |v| base = v }
			tour_map(CFG[:bmap] || 5)
			fights = CFG[:fights] || 60
			fights.times do |n|
				party
				drive("fight_#{n}", 'CC..', 4000, loop: true, every: 9999, step: 8) { wild(%i[GYARADOS PIDGEY SNORLAX EEVEE][n % 4], 12) }
				GC.start
			end
			QARound.note('step', "fights: #{fights} battles") if defined?(QARound)
			QARound.note('done', 'fights') if defined?(QARound)
		end
	end
end

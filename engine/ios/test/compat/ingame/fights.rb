# Many battles one after the other, for the memory that run.mjs reads meanwhile
# (part "fights" of the round, any game: input "fights" of android-games.yml).
# How many depends on how fast the machine is: it stops by itself before the
# round's own time ends. Too few, or one that does not end, is an error.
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
			clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
			most = CFG[:fights] || 40
			least = [15, most].min
			start = clock.call
			stuck = []
			played = 0
			while played < most && clock.call - start < (CFG[:fight_minutes] || 35) * 60 && stuck.length < 3
				party
				ended = false
				drive("fight_#{played}", 'CC..', 4000, loop: true, every: 9999, step: 8) do
					r = wild(%i[GYARADOS PIDGEY SNORLAX EEVEE][played % 4], 12)
					ended = true
					r
				end
				stuck << played unless ended
				played += 1
				GC.start
			end
			return unless defined?(QARound)
			said = if stuck.any? then 'some battles do not end'
			       elsif played < least then 'too few battles in the time'
			       else 'many battles, all to the end'
			       end
			QARound.note('step', "fights: #{said}")
			QARound.note('info', format('fights: %d battles in %d s, not ended: %s', played, clock.call - start, stuck.join(' ')))
			QARound.note('done', 'fights')
		end
	end
end

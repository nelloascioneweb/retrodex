# Round of the games, first part: read before win32_wrap.rb, so that nothing it
# writes in the log is missed. Every line goes to files/qa/round.txt, which
# run.mjs reads, cleans of the game's own words and compares with
# expected/<game>.txt.
# Array#first is written again by a game (This Gym of Mine): not used here.
module QARound
	FILE = File.open(File.join(File.dirname(ENV['RETRODEX_PRELOAD'].to_s), '../qa/round.txt'), 'a')
	FILE.sync = true

	def self.note(kind, text)
		FILE.write("#{kind}\t#{text.to_s.dup.force_encoding('UTF-8').scrub('?').gsub(/\s*\n\s*/, ' | ')}\n")
	rescue StandardError
	end

	# What an error is, without the words of the game: run.mjs keeps only its
	# class, the unknown name and the places.
	def self.error(where, e)
		places = (e.backtrace || []).reject { |l| l =~ /<internal/ }[0, 3].join(' < ')
		note('error', "#{where}\t#{e.class}\t#{e.message.to_s[0, 300]}\t#{places}")
	end
end

# Where the game is, for a round that hangs: written over every few seconds.
Thread.new do
	main = Thread.main
	at = File.join(File.dirname(ENV['RETRODEX_PRELOAD'].to_s), '../qa/stack.txt')
	loop do
		sleep 8
		File.write(at, (main.backtrace || []).reject { |l| l =~ /<internal/ }[0, 60].join(' < '))
	rescue StandardError
	end
end

# The table being read when nothing more comes: only the names every Essentials has.
module QARound
	TABLES = /\A(?:abilities|animations|berry_\w+|connections|encounters|items|map_metadata|messages\w*|metadata|moves|phone|player_metadata|regional_dexes|ribbons|species\w*|town_map|trainer\w*|types|shadow_\w+|dungeon\w*)\.dat\z/i
	def self.reading(name)
		base = File.basename(name.to_s)
		note('reading', base =~ TABLES ? base : 'another file')
	end
end

class << System
	alias_method :qa_round_puts, :puts
	def puts(*args)
		args.each { |a| QARound.note('fix', a) if a.to_s.start_with?('[Retrodex]') }
		qa_round_puts(*args)
	end
end

# The last errors met, also those the game shows by itself: told if it closes.
$qa_met = []
TracePoint.new(:raise) { |t| $qa_met = [*$qa_met, t.raised_exception][-3, 3] || [*$qa_met, t.raised_exception] }.enable

at_exit do
	$qa_met.each { |x| QARound.error('before the game ended', x) unless x.is_a?(SystemExit) }
	e = $!
	QARound.error('the game ended', e) if e && !e.is_a?(SystemExit)
	QARound.note('step', "the game closed itself") if e.is_a?(SystemExit) || e.nil?
end

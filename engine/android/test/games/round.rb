# Round of the games, parts "maps" and "play": the tools of
# engine/ios/test/compat/ingame do the work; here no picture is kept, only what
# it looked like, and the words of the game are only counted.

# Until the new game is ready, the confirm button is pressed every now and then:
# some games ask for the language before their first scene (Unbreakable Ties),
# or something when a game starts (Copper).
module QAConfirm
	%i[trigger? press? repeat?].each do |m|
		engine = Input.singleton_class.instance_method(m)
		define_method(m) do |b, *rest|
			# As in start.rb: a game that keeps the old method would come back here.
			next engine.bind_call(self, b, *rest) if @qa_asking
			next true if !$qa_ready && $qa_pre_frames.to_i % 30 == 0 &&
				(b == (Input.const_get(:C) rescue nil) || %i[C USE].include?(b.to_s.to_sym))
			begin
				@qa_asking = true
				super(b, *rest)
			ensure
				@qa_asking = false
			end
		end
	end
end
Input.singleton_class.prepend(QAConfirm)

module QA
	class << self
		alias_method :round_log, :log
		# An error that stops the tool must end the round, not leave it waiting.
		def log(tag, msg)
			round_log(tag, msg)
			text = msg.to_s.dup.force_encoding('UTF-8').scrub('?')
			case tag.to_s
			when 'cur' then heard_cur(text)
			when 'play' then told(text) if @playing
			when 'fatal'
				QARound.note('step', "#{CFG[:parts][0]}: the tool STOPPED")
				QARound.note('error', "#{CFG[:parts][0]} stopped\t#{$1}\t#{$2}\t#{$3}") if text =~ /([A-Z]\w*(?:::\w+)*): (.*) @ (.*)\z/m
				QARound.note('done', 'stopped')
			end
		end

		alias_method :round_setup, :setup_game
		def setup_game
			round_setup
		ensure
			$qa_ready = true
		end

		def heard_cur(text)
			@began = Process.clock_gettime(Process::CLOCK_MONOTONIC) if @playing
			QARound.note('cur', text)
		end

		# Instead of a picture: is there anything to see?
		def shot(name)
			b = Graphics.qa_snap
			s = Bitmap.new(16, 12)
			s.stretch_blt(s.rect, b, b.rect)
			colors = (0...16).to_a.product((0...12).to_a).map { |x, y| c = s.get_pixel(x, y); [c.red.to_i, c.green.to_i, c.blue.to_i] }
			s.dispose
			b.dispose
			@shots = @shots.to_i + 1
			(@dark ||= []) << name if colors.all? { |c| c.max < 8 }
			(@flat ||= []) << name if colors.uniq.length == 1
		end

		def seen(part)
			# A picture may fall in the dark between two scenes, and that changes
			# with the speed of the machine: red only when they are many.
			many = (@dark || []).length * (part == 'maps' ? 10 : 4) > @shots.to_i
			QARound.note('step', "#{part}: #{many ? 'too many' : 'few or no'} pictures all black")
			QARound.note('info', "#{part}: #{@shots.to_i} pictures, black: #{(@dark || [])[0, 12].join(' ')}; one colour: #{(@flat || []).length}")
		end

		def fails(part)
			file = File.join(OUT, 'errors.txt')
			return unless File.file?(file)
			File.readlines(file).each do |l|
				l = l.dup.force_encoding('UTF-8').scrub('?').chomp
				next unless l =~ /\A(\S+) (?:EXC|PRINTEXC) ([\w:]+): (.*) @ (.*)\z/ || l =~ /\A(pbChangePlayer) ([\w:]+): (.*) @ (.*)\z/
				QARound.note('error', "#{part} #{$1}\t#{$2}\t#{$3}\t#{$4}")
			end
		end

		# Maps spread evenly over the game, then its start map, a save, the texts.
		def part_maps
			setup_game
			ids = map_ids
			want = CFG[:maps] || 40
			ids = (0...want).map { |i| ids[i * (ids.length - 1) / [want - 1, 1].max] }.uniq if ids.length > want
			t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
			seen_maps = 0
			ids.each do |id|
				$qa_where = format('Map%03d', id)
				QARound.note('cur', "map #{id}")
				begin
					tour_map(id)
					seen_maps += 1
				rescue Exception => e
					log('errors', "#{$qa_where} EXC #{err(e)}")
				end
			end
			QARound.note('step', "maps: #{seen_maps} of #{ids.length} seen")
			QARound.note('info', format('maps: %.1f s each', (Process.clock_gettime(Process::CLOCK_MONOTONIC) - t) / ids.length))
			fails('maps')
			seen('maps')
			save_here
			texts
			QARound.note('done', 'maps')
		end

		def save_here
			QARound.note('cur', 'save')
			start = CFG[:bmap] || (load_data('Data/System.rxdata').start_map_id rescue nil) || map_ids.first
			$game_temp.player_new_map_id = start
			$game_temp.player_new_x, $game_temp.player_new_y, $game_temp.player_new_direction = $qa_place = place(start)
			$scene.transfer_player
			$game_temp.transition_processing = false
			Graphics.transition(0)
			frames(3)
			who = trainer_now
			who.money = 4321
			# A game that hides why it could not save tells it here.
			hidden = []
			trace = TracePoint.new(:raise) do |t|
				hidden << t.raised_exception
				# Only the names of the variables in that line of the game.
				at = t.raised_exception.backtrace_locations&.find { |l| l.lineno > 0 && l.path =~ /\A\d+:/ }
				next unless at
				line = $RGSS_SCRIPTS[at.path.to_i][3].to_s.lines[at.lineno - 1].to_s.b rescue next
				QARound.note('info', "save: with #{line.scan(/[$@][a-z_]\w*(?:\.\w+)*/i).join(', ')}")
			end
			# Uranium counts the time played from here (the title screen sets them).
			$totalPlayTime ||= 0
			$loadTime ||= Time.now.to_i
			# Uranium: 0 is no save yet, its page of the saves gives the number.
			if $PokemonSystem.respond_to?(:lastsave=) && $PokemonSystem.lastsave == 0
				$PokemonSystem.lastsave = 1
				QARound.note('info', "save: number 1, #{Object.instance_method(:pbSave).parameters.inspect}")
			end
			ok = trace.enable { save_game }
			hidden[0, 5].each { |e| QARound.error('save, hidden by the game', e) } unless ok
			if defined?(SaveData)
				ways = %i[exists? get_newest_save_slot get_full_path each_slot].select { |m| SaveData.respond_to?(m) }
				QARound.note('info', "save: #{Game.method(:save).parameters.inspect}, #{ways.join(' ')}, #{SaveData.respond_to?(:exists?) && SaveData.method(:exists?).arity <= 0 ? SaveData.exists? : '?'}")
				if SaveData.respond_to?(:get_newest_save_slot)
					path = SaveData.get_full_path(slot).to_s
					QARound.note('info', "save: slots from #{SaveData.constants.sort.join(' ')}, file #{File.size?(path).inspect}, folder #{File.directory?(File.dirname(path))}, writable #{File.writable?(File.dirname(path))}, answer #{ok.class}, errors #{hidden.map(&:class).tally}")
				end
			end
			files = Dir.glob('{*,*/*}.rxdata').reject { |f| f =~ /\AData/i }.select { |f| Time.now - File.mtime(f) < 120 }
			QARound.note('step', "save: #{ok ? 'done' : 'NOT done'}")
			names = files.map { |f| "#{File.basename(f, '.rxdata').gsub(/[a-z]+/i) { |w| w =~ /\A(?:game|save|file|auto|slot|autosave|backup|bak)\z/i ? w : '*' }} of #{File.size(f)}" }
			QARound.note('info', "save: #{files.length} files next to the game: #{names.join(', ')}")
			File.write(File.join(DIR, 'saved.txt'), "#{$game_map.map_id}\t#{who.money}")
		rescue Exception => e
			QARound.error('save', e)
			QARound.note('step', 'save: NOT done')
		end

		def trainer_now
			(defined?($player) && $player) || $Trainer
		end

		def place(id)
			m = load_data(format('Data/Map%03d.rxdata', id))
			[m.width / 2, m.height / 2, 2]
		end

		def save_game
			# Games with the plugin Auto Multi Save keep many saves, each with its name.
			if defined?(SaveData) && SaveData.respond_to?(:get_newest_save_slot)
				return Game.save(slot)
			end
			return Game.save if defined?(Game) && Game.respond_to?(:save)
			pbSave
		end

		def slot
			return SaveData::MANUAL_SLOTS[0] if defined?(SaveData::MANUAL_SLOTS)
			names = []
			SaveData.each_slot { |name, *| names << name } if SaveData.respond_to?(:each_slot)
			names.find { |name| name.is_a?(String) && name !~ /auto/i } || names[0] || 'File A'
		end

		# Corrections of the texts (RetrodexKeyTexts): which find their sentence,
		# and how many texts still name a key of a PC. Only numbers leave the game.
		PC_KEYS = /\bF(?:[1-9]|1[0-2])\b|\b(?:ESC|Esc|INVIO|ENTER|CTRL|Ctrl|SHIFT|Shift)\b|\b(?:tasto|tecla|touche|key) '?[A-Z]'?(?![\w'])|(?<![\w'])'?[A-Z]'? key\b|\b[Pp](?:ress|remi|ulsa|resiona) (?:Enter|Invio|Alt|ALT)\b/

		def texts
			return unless defined?(RetrodexKeyTexts)
			QARound.note('cur', 'texts')
			used = Hash.new(0)
			left = Hash.new(0)
			table = RetrodexKeyTexts.table
			seen = {}
			each_text do |from, s|
				next if s.length < 3 || seen[s]
				seen[s] = true
				hit = s.match?(RetrodexKeyTexts.any)
				table.each_with_index { |(re, _), i| used[i] += 1 if s.match?(re) } if hit
				left[from] += 1 if RetrodexKeyTexts.fix(s).match?(PC_KEYS)
			end
			table.each_with_index { |(re, _), i| QARound.note('text', "#{re.source[0, 60]}: #{used[i] > 0 ? 'used' : 'finds nothing'}") }
			%w[maps files scripts].each { |k| QARound.note('step', "texts: #{left[k]} in the #{k} still name a key of a PC") }
			QARound.note('info', "texts: #{seen.length} read")
		rescue Exception => e
			QARound.error('texts', e)
		end

		def each_text
			each_event_list do |_, list|
				said = nil
				list.each do |c|
					case c.code
					when 101 then (yield 'maps', said if said); said = c.parameters[0].to_s.dup
					when 401 then said = "#{said} #{c.parameters[0]}"
					else
						(yield 'maps', said if said)
						said = nil
						c.parameters[0].each { |x| yield 'maps', x.to_s } if c.code == 102 && c.parameters[0].is_a?(Array)
					end
				end
				yield 'maps', said if said
			end
			names = Dir.glob('Data/*.dat').select { |f| File.basename(f) =~ /messag|ital|engl|span|espa|fren|fran|lang|intl/i }
			names.each do |f|
				strings(load_data(f)) { |s| yield 'files', s }
			rescue StandardError, SystemStackError => e
				QARound.note('info', "texts: #{File.basename(f)} not read, #{e.class}")
			end
			all_sources do |_, src|
				src.dup.force_encoding('UTF-8').scrub('?').scan(/_INTL\(\s*"((?:[^"\\]|\\.)*)"/m) { |m| yield 'scripts', m[0] }
			end
		end

		def strings(o, deep = 0, &blk)
			case o
			when String
				s = o.dup.force_encoding('UTF-8')
				blk.call(s) if s.valid_encoding?
			when Array then o.each { |x| strings(x, deep + 1, &blk) } if deep < 8
			when Hash then o.each_value { |x| strings(x, deep + 1, &blk) } if deep < 8
			end
		end

		# Battles, menus and the rest: each result is told as soon as y_play.rb
		# writes it, so that a round cut short still says how far it got.
		if method_defined?(:part_play)
			WAIT = 200 # seconds for one battle or one menu

			def told(msg)
				tag, what, = msg.chomp.split("\t", 3)
				return unless tag =~ /\A(?:wild|trainer|menu|mart|map|pc|name|egg|evo)(?:_|\z)/ && what
				case what
				when /\Aok/ then QARound.note('step', "play #{tag}: done")
				when /\ASTOP/ then QARound.note('step', "play #{tag}: not finished in its time")
				when /\AERR ([\w:]+): (.*) @ (.*)\z/
					QARound.note('step', "play #{tag}: ERROR")
					QARound.note('error', "play #{tag}\t#{$1}\t#{$2}\t#{$3}")
				end
				QARound.note('info', format('play %s: %d frames in %d s', tag, @fcount.to_i, Process.clock_gettime(Process::CLOCK_MONOTONIC) - @began)) if @began
			end

			alias_method :round_tick, :tick
			def tick
				@limit = 0 if @auto && @began && Process.clock_gettime(Process::CLOCK_MONOTONIC) - @began > WAIT
				round_tick
			end

			alias_method :round_play, :part_play
			def part_play
				srand(1)
				@playing = true
				round_play
				@playing = false
				fails('play')
				seen('play')
				QARound.note('done', 'play')
			end
		end
	end
end

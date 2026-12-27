# Round of the games, parts "start" and "reopen": the game runs as a player has
# it, and only the confirm button is pressed. start: from the title to the first
# map. reopen: from the title to the map of the save made by the part "maps".
module QARound
	QA_DIR = File.join(File.dirname(ENV['RETRODEX_PRELOAD'].to_s), '../qa')
	PART = eval(File.read(File.join(QA_DIR, 'cfg.rb')))[:parts][0]

	# Games that write Input.trigger? again and keep the old one under another
	# name (Uranium) would come back here for ever: from inside, go straight to
	# the engine's.
	module Press
		CONFIRM = [:C, :USE]
		%i[trigger? press? repeat?].each do |m|
			engine = Input.singleton_class.instance_method(m)
			define_method(m) do |b, *rest|
				next engine.bind_call(self, b, *rest) if @qa_asking
				hit = b.is_a?(Integer) ? b == QARound.confirm : CONFIRM.include?(b.to_s.to_sym)
				next true if hit && QARound.press
				begin
					@qa_asking = true
					super(b, *rest)
				ensure
					@qa_asking = false
				end
			end
		end
	end

	# The menu of the title: "New Game" or "Continue" is not always where the
	# cursor starts (Re:Union: with the confirm button alone, for ever "Check for
	# Update").
	module TitleMenu
		def pbChoose(commands, *rest)
			want = PART == :start ? 'New Game' : 'Continue'
			return super unless commands.is_a?(Array)
			names = [want, (_INTL(want) rescue want)]
			at = commands.index { |c| names.include?(c.to_s) }
			window = @sprites && @sprites['cmdwindow']
			QARound.note('info', "#{PART}: title menu of #{commands.length}, cursor at #{window.respond_to?(:index) ? window.index.inspect : '?'}, #{want} at #{at.inspect}")
			window.index = at if at && window.respond_to?(:index=)
			super
		end
	end

	class << self
		attr_reader :press

		def confirm
			c = Input.const_get(:C) rescue nil
			c.is_a?(Integer) ? c : 13
		end

		# Before every frame of the game.
		def frame
			return if @over || @inside
			@frames = @frames.to_i + 1
			note('beat', @frames) if @frames % 400 == 0
			@press = @frames % 12 == 0 && !(defined?(RetrodexKeysPage) && RetrodexKeysPage.instance_variable_get(:@open))
			scene = $scene.class.to_s
			if scene != @scene
				@scene = scene
				note('at', scene)
			end
			# Its name has no _ before Essentials 17.
			menu = %i[PokemonLoad_Scene PokemonLoadScene].find { |c| Object.const_defined?(c) } unless @menu
			if menu
				@menu = true
				Object.const_get(menu).prepend(TitleMenu)
			end
			return unless on_map?
			@map_frames = @map_frames.to_i + 1
			arrived if @map_frames == 60
		rescue Exception => e
			error('the check itself', e)
			over
		end

		# One frame counts once, also when update was wrapped more than once.
		def once
			frame
			was, @inside = @inside, true
			yield
		ensure
			@inside = was
		end

		def on_map?
			$scene && $scene.class.to_s =~ /\AScene_Map\z/ && $game_map && $game_map.map_id.to_i > 0 && $game_player ? true : false
		end

		def arrived
			if PART == :start
				note('step', 'start: from the title to the first map')
			else
				want = File.read(File.join(QA_DIR, 'saved.txt')).split("\t") rescue []
				trainer = (defined?($player) && $player) || $Trainer
				same = [$game_map.map_id.to_s, trainer.money.to_s] == want
				saves = Dir.glob('{*,*/*}.rxdata').reject { |f| f =~ /\AData/i }.map { |f| File.size(f) }
				note('info', "reopen: files next to the game of #{saves.join(', ')} bytes")
				Dir.glob('*.rxdata').select { |f| File.size(f) < 2000 }.each { |f| note('info', "reopen: a small one holds #{QASaves.shape(File.open(f, 'rb') { |io| Marshal.load(io) })}"[0, 900]) }
				note('info', "reopen: map #{$game_map.map_id}, money #{trainer.money}, saved #{want.join(', ')}")
				note('step', "reopen: the save goes on #{same ? 'from where it was' : 'from ANOTHER place'}")
			end
			over
		end

		def over
			@over = true
			@press = false
			note('done', PART)
		end
	end
end

Input.singleton_class.prepend(QARound::Press)

class << Graphics
	alias_method :qa_round_update, :update
	def update(*args)
		QARound.once { qa_round_update(*args) }
	end
	# Uranium and others write Graphics.update again while their scripts load.
	def singleton_method_added(name)
		return unless name == :update && !@qa_wrapping
		@qa_wrapping = true
		n = (@qa_wraps = @qa_wraps.to_i + 1)
		singleton_class.send(:alias_method, :"qa_round_update_#{n}", :update)
		define_singleton_method(:update) do |*args|
			QARound.once { send(:"qa_round_update_#{n}", *args) }
		end
		@qa_wrapping = false
	end
end

if defined?(RetrodexKeysPage)
	class << RetrodexKeysPage
		alias_method :qa_round_show, :show
		def show(*args)
			QARound.note('page', 'open')
			qa_round_show(*args)
			QARound.note('step', "#{QARound::PART}: the page of the controls opens and closes") if QARound::PART == :start
			QARound.note('page', 'closed')
		end
	end
end

# Which table is being read, for a start that never ends.
module QAReading
	def load_data(name, *rest)
		QARound.reading(name) unless $scene
		super
	end
end
Object.prepend(QAReading)

# Where a game looks for its saves before the menu of the title: a new word has
# only its length here, the log is public.
module QASaves
	def self.shape(o)
		case o
		when Array then "[#{o.map { |x| shape(x) }.join(', ')}]"
		when Hash then "{#{o.map { |k, v| "#{k.is_a?(Symbol) ? k : shape(k)} => #{shape(v)}" }.join(', ')}}"
		when String then "text of #{o.length}"
		when Numeric, nil, true, false then o.inspect
		else "#{o.class}(#{o.instance_variables.map { |v| "#{v}: #{shape(o.instance_variable_get(v))}" }.join(', ')})"
		end
	end

	def self.look(path, there)
		return if $scene.class.to_s =~ /\AScene_Map/ || path.to_s !~ /\.(?:rxdata|rvdata2?)\z/i || path.to_s =~ %r{(?:\A|/)Data/}i
		name = File.basename(path.to_s).gsub(/[a-z]{3,}/i) { |w| w =~ /\A(?:game|save|file|auto|slot|rxdata)\z/i ? w : "<#{w.length}>" }
		line = "#{name} #{there ? 'found' : 'not there'}"
		return if (@told ||= []).include?(line) || @told.length > 12
		@told << line
		QARound.note('info', "#{QARound::PART}: looks for #{line}")
	end
	%i[exist? file? open].each do |m|
		define_method(m) do |path, *rest, &block|
			ok = false
			super(path, *rest, &block).tap { |r| ok = r ? true : false }
		ensure
			QASaves.look(path, ok) if path.is_a?(String)
		end
	end
end
[File, FileTest].each { |c| c.singleton_class.prepend(QASaves) } if QARound::PART == :reopen

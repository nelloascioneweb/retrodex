module QA
	class Stop < Exception; end
	KEYS = { 'C' => 13, 'B' => 12, 'A' => 11, 'D' => 2, 'L' => 4, 'R' => 6, 'U' => 8 }
	class << self
		attr_accessor :auto, :fcount, :limit, :tag, :every, :seq
	end
	# seq: string of keys, one each :step frames; '.' waits; '*' = take picture
	def self.tick
		return unless @auto
		@fcount += 1
		if @fcount > @limit
			@auto = nil
			raise Stop, "limite #{@limit} fotogrammi"
		end
		step = @step || 10
		if @fcount % step == 0
			i = @fcount / step
			k = @loop ? @seq[i % @seq.length] : (@seq[i] || 'B')
			(shot("#{@tag}_#{format('%05d', @fcount)}"); k = nil) if k == '*'
			@key = KEYS[k]
		else
			@key = nil
		end
		shot("#{@tag}_#{format('%05d', @fcount)}") if @every && @fcount % @every == 0
	end
	def self.key; @key; end
	def self.hook_input
		return if @hooked
		@hooked = true
		class << Graphics
			alias_method :qa_update2, :qa_update
			def qa_update(*a); r = qa_update2(*a); QA.tick; r; end
		end
		mod = Module.new do
			%i[trigger? repeat? press?].each do |m|
				define_method(m) do |b, *r|
					next super(b, *r) unless QA.auto
					k = QA.key
					v = (b.is_a?(Integer) ? b : ({ C: 13, B: 12, A: 11, DOWN: 2, LEFT: 4, RIGHT: 6, UP: 8, USE: 13, BACK: 12, ACTION: 11 }[b.to_s.to_sym]))
					k && (v == k)
				end
			end
			%i[dir4 dir8].each { |m| define_method(m) { QA.auto ? 0 : super() } }
		end
		Input.singleton_class.prepend(mod)
		# Our own controls page reads the real buttons: nobody would close it here.
		RetrodexKeysPage.define_singleton_method(:show) { |*| QA.log('play', 'pagina dei comandi') } if defined?(RetrodexKeysPage)
		KEYS.each_key { |k| c = { 'C' => :C, 'B' => :B, 'A' => :A }[k]; KEYS[k] = Input.const_get(c) if c && Input.const_defined?(c) && Input.const_get(c).is_a?(Integer) }
	end
	def self.drive(tag, seq, limit, o = {})
		$qa_where = tag
		log('cur', tag)
		@tag = tag; @seq = seq; @limit = limit; @fcount = 0; @loop = o[:loop]; @every = o[:every]; @step = o[:step]
		@auto = true
		r = nil
		begin
			r = yield
			log('play', "#{tag}\tok #{@fcount}\t#{r.inspect[0, 80]}")
		rescue Stop => e
			log('play', "#{tag}\tSTOP #{e.message} @ #{(e.backtrace || []).reject { |l| l =~ /win32_wrap/ }[0, 6].join(' < ')}")
		rescue Exception => e
			log('play', "#{tag}\tERR #{err(e)}")
		end
		@auto = nil
		if r.nil?
			begin
				ObjectSpace.each_object(Viewport) { |v| v.visible = false rescue nil } if CFG[:hidevp]
				$scene = Scene_Map.new unless $scene.is_a?(Scene_Map)
				($scene.disposeSpritesets rescue nil); $scene.createSpritesets
			rescue Exception => e
				log('play', "pulizia #{err(e)}")
			end
		end
		begin
			$game_temp.in_battle = false rescue nil
			$game_temp.in_menu = false rescue nil
			Graphics.transition(0)
			Graphics.brightness = 255 rescue nil
		rescue Exception
		end
		r
	end
	def self.modern?; defined?(GameData::Species) && defined?(Pokemon) ? true : false; end  # GS Vitro has a GameData of its own
	# Reborn and games on its framework (Desolation): symbols, $cache.
	def self.reb?; CFG[:game] == 'reborn' || (!modern? && !defined?(PBSpecies) && defined?($cache) && $cache.respond_to?(:pkmn)) ? true : false; end
	def self.trainer; ($player if defined?($player)) || $Trainer; end
	def self.make(sp, lv)
		return Pokemon.new(sp, lv) if modern?
		PokeBattle_Pokemon.new(sp.is_a?(Symbol) && defined?(PBSpecies) && CFG[:game] != 'reborn' ? PBSpecies.const_get(sp) : sp, lv, $Trainer)
	end
	def self.party
		trainer.party.clear
		@rot = (@rot || 0) + 1
		[[:MEWTWO, :PSYCHIC], [:GYARADOS, :SURF], [:CHARIZARD, :FLAMETHROWER]].rotate(@rot).each do |s, m|
			x = make(s, 100); trainer.party << x
			begin
				mv = defined?(Pokemon::Move) ? Pokemon::Move.new(m) : PBMove.new(QA.reb? ? m : PBMoves.const_get(m))
				x.moves[0] = mv
			rescue Exception => e
				log('play', "mossa #{m} #{err(e)}")
			end
		end
		trainer.party.each { |x| x.calc_stats rescue x.calcStats rescue nil }
	end
	def self.sp(s); (modern? || QA.reb?) ? s : PBSpecies.const_get(s); end
	def self.trainers
		out = []
		if modern?
			GameData::Trainer::DATA.each_value { |t| out << [t.trainer_type, (t.real_name rescue t.name), (t.version rescue 0)] }
			out.uniq
		elsif QA.reb?
			$cache.trainers.each { |ty, h| h.each { |nm, arr| arr.each { |a| out << [ty, nm, a[0]] } } }
			out
		else
			load_data('Data/trainers.dat').each { |t| out << [t[0], t[1], t[4]] }
			out
		end
	end
	def self.fight_trainer(t)
		if modern? && defined?(TrainerBattle) && TrainerBattle.respond_to?(:start) then TrainerBattle.start(t[0], t[1], t[2])
		elsif modern? then pbTrainerBattle(t[0], t[1], nil, false, t[2])
		else pbTrainerBattle(t[0], t[1], '...', false, t[2])
		end
	end
	def self.wild(s, l)
		defined?(WildBattle) && WildBattle.respond_to?(:start) ? WildBattle.start(s, l) : pbWildBattle(sp(s), l)
	end
	def self.no_save
		[['Game', :save], ['Object', :pbSave]].each do |o, m|
			k = Object.const_get(o) rescue next
			if o == 'Game' then k.define_singleton_method(m) { |*a, **kw| QA.log('play', 'SALVA richiesto'); true }
			else Object.class_eval { define_method(:pbSave) { |*a| QA.log('play', 'SALVA richiesto'); true } }
			end
		end
	end
	def self.part_play
		$qa_real_msg = true
		setup_game
		hook_input; no_save
		if File.exist?('Data/PkmnAnimations.rxdata') && !$pkmn_animations && CFG[:game] == 'opalo'
			$pkmn_animations = load_data('Data/PkmnAnimations.rxdata')
		end
		base = Graphics.frame_rate
		Graphics.frame_rate = 240
		Graphics.define_singleton_method(:frame_rate) { base }
		Graphics.define_singleton_method(:frame_rate=) { |v| base = v }
		$qa_tour = true
		t = trainer
		%i[has_pokedex= has_pokegear= has_running_shoes= pokedex= pokegear=].each { |m| (t.send(m, true) if t.respond_to?(m) && !(m == :pokedex= && (modern? || QA.reb?))) rescue nil }
		(t.pokedex.unlock(-1); t.pokedex.unlock(0)) rescue nil
		tour_map(CFG[:bmap] || ((load_data('Data/System.rxdata').start_map_id rescue nil) || 5))
		%i[POTION POKEBALL RARECANDY TOWNMAP BICYCLE ORANBERRY TM01 MASTERBALL].each { |i| ($bag ? $bag.add(i, 5) : $PokemonBag.pbStoreItem((modern? || QA.reb?) ? i : PBItems.const_get(i), 5)) rescue log('play', "item #{i}: #{$!.class}") }
		party; ($PokemonSystem.battlestyle = 1) rescue nil
		only = CFG[:play]
		run = lambda { |n| !only || only.include?(n) }
		(CFG[:wild] || %i[RATTATA GYARADOS PIKACHU]).each { |w| drive("wild_#{w}", 'CC..CC.B', 6000, loop: true, every: 60, step: 8) { wild(w, 12) }; party } if run[:wild]
		if run[:trainer]
			ts = trainers; log('play', "allenatori #{ts.length}")
			n = CFG[:nt] || 4
			(0...n).map { |i| ts[i * (ts.length - 1) / [n - 1, 1].max] }.each_with_index { |x, i| drive("trainer_#{i}", 'CC..CC.BR.', 5000, loop: true, every: 60, step: 8) { log('play', x.inspect); fight_trainer(x) }; party }
		end
		if run[:menu]
			d = CFG[:mdir] || 'D'
			(0..(CFG[:mn] || 8)).each { |i| drive("menu_#{i}", '..' + d * i + '.*C....*' + 'D.*C..*D.*RR.*BB.*BBBBBB', 1500, step: 8) { $scene.call_menu; :chiuso } }
		end
		if run[:misc]
			drive('mart', '..CC..CC..*D.*D.*C..*CC..*BBBBBBBBBBBB', 1500, step: 8) { pbPokemonMart((modern? || QA.reb?) ? %i[POTION POKEBALL ANTIDOTE] : [PBItems::POTION, PBItems::POKEBALL]) }
			drive('map', '...*RRDD.*BBBB', 900, step: 8) { pbShowMap }
			drive('pc', '..CC..CC..*CC..*C..*R.*D.*C.*BBBBBBBBBBBBBBB', 2500, step: 8) { pbPokeCenterPC }
			drive('name', '..*CCC.*RRC.*', 600, step: 8) { pbEnterPlayerName('Nome?', 0, 7) }
			drive('egg', 'CC..', 2500, loop: true, every: 60, step: 8) { pbHatchAnimation(trainer.party[0]) }
			drive('evo', 'CC..', 3000, loop: true, every: 60, step: 8) { e = defined?(PokemonEvolutionScene) ? PokemonEvolutionScene.new : PokemonEvolution_Scene.new; x = make(:MAGIKARP, 50); e.pbStartScreen(x, QA.reb? ? { species: :GYARADOS, form: 0 } : sp(:GYARADOS)); e.pbEvolution; e.pbEndScreen }
		end
	end

	def self.blank?(b)
		return 'nobitmap' if !b || b.disposed?
		(0...b.width).step(3) { |x| (0...b.height).step(3) { |y| return nil if b.get_pixel(x, y).alpha > 0 } }
		"blank #{b.width}x#{b.height}"
	end
	def self.chk(tag, what)
		ab = yield
		return log('data', "#{tag}\t#{what}\tNIL") if ab.nil?
		b = ab.respond_to?(:bitmap) ? ab.bitmap : ab
		r = blank?(b)
		log('data', "#{tag}\t#{what}\t#{r}") if r
		ab.dispose rescue nil
	rescue Exception => e
		log('data', "#{tag}\t#{what}\t#{err(e)}")
	end
	# species, trainers, items: as each game finds its own files
	def self.part_data
		setup_game
		n = 0
		if modern?
			GameData::Species.each do |s|
				n += 1; log('cur', "specie #{n}") if n % 50 == 0; Graphics.qa_update if n % 20 == 0
				id = "#{s.species}_#{s.form}"
				chk('front', id) { %w[reunion ut anil].include?(CFG[:game]) ? GameData::Species.sprite_bitmap(s.species, s.form) : (f = GameData::Species.front_sprite_filename(s.species, s.form); f && AnimatedBitmap.new(f)) }
				chk('back', id) { %w[reunion ut anil].include?(CFG[:game]) ? GameData::Species.sprite_bitmap(s.species, s.form, 0, false, false, true) : (f = GameData::Species.back_sprite_filename(s.species, s.form); f && AnimatedBitmap.new(f)) }
				chk('icon', id) { f = GameData::Species.icon_filename(s.species, s.form); f && AnimatedBitmap.new(f) }
				c = GameData::Species.cry_filename(s.species, s.form) rescue $!.class
				log('data', "cry\t#{id}\tNIL") if c.nil?
			end
			GameData::Item.each { |i| chk('item', i.id) { f = GameData::Item.icon_filename(i.id); f && AnimatedBitmap.new(f) } }
			GameData::TrainerType.each { |i| chk('ttype', i.id) { f = GameData::TrainerType.front_sprite_filename(i.id); f && AnimatedBitmap.new(f) } }
		elsif QA.reb?
			$cache.pkmn.keys.each do |s|
				n += 1; log('cur', "specie #{n}") if n % 50 == 0; Graphics.qa_update if n % 20 == 0
				x = make(s, 20) rescue (log('data', "pkmn\t#{s}\t#{err($!)}"); next)
				chk('front', s) { pbLoadPokemonBitmap(x, false) }
				chk('back', s) { pbLoadPokemonBitmap(x, true) }
				chk('icon', s) { pbPokemonIconBitmap(x, false) }
			end
			$cache.items.keys.each { |i| chk('item', i) { AnimatedBitmap.new(pbItemIconFile(i)) } }
		else
			(1..PBSpecies.maxValue).each do |s|
				n += 1; log('cur', "specie #{n}") if n % 50 == 0; Graphics.qa_update if n % 20 == 0
				chk('front', s) { pbLoadSpeciesBitmap(s) }
				chk('back', s) { pbLoadSpeciesBitmap(s, false, 0, false, false, true) }
				x = PokeBattle_Pokemon.new(s, 20, $Trainer) rescue (log('data', "pkmn\t#{s}\t#{err($!)}"); next)
				chk('icon', s) { f = pbPokemonIconFile(x); f && AnimatedBitmap.new(f) }
				c = pbCryFile(s) rescue $!.class
				log('data', "cry\t#{s}\tNIL") if c.nil?
			end
			(1..PBItems.maxValue).each { |i| chk('item', i) { f = pbItemIconFile(i); f && AnimatedBitmap.new(f) } }
		end
		log('data', "# specie #{n}")
		ts = trainers; log('data', "# allenatori #{ts.length}")
		ts.each_with_index do |x, i|
			log('cur', "allenatore #{i}") if i % 100 == 0; Graphics.qa_update if i % 20 == 0
			begin
				r = pbLoadTrainer(x[0], x[1], x[2])
				log('data', "trainer\t#{x.inspect}\tNIL") if r.nil?
			rescue Exception => e
				log('data', "trainer\t#{x.inspect}\t#{err(e)}")
			end
		end
	end
end

module QA
	class << self
		alias_method :hook_late, :hook
		def hook
			return if $qa_started
			$qa_hooks = ($qa_hooks || 0) + 1
			return hook_late unless CFG[:force] && $qa_hooks > CFG[:force] && $scene.nil?
			$scene = false
			$mouse ||= Class.new { def method_missing(*a); nil; end; def respond_to_missing?(*a); true; end }.new
			{ tilesets: 'Tilesets', animations: 'Animations', common_events: 'CommonEvents', system: 'System' }.each { |k, f| eval("$data_#{k} ||= load_data('Data/#{f}.rxdata')") }
			Object.class_eval { def pbRoamPokemon(*a); end }
			(class << Kernel; def pbStartOver(*a); $game_switches[NEW_VERSION_SWITCH] = true; end; end)
			Object.class_eval { def pbConvertDex(*a); end }
			PokemonGlobalMetadata.class_eval { alias_method :qa_rh, :roamHistory; def roamHistory; qa_rh || []; end } rescue nil
			hook0
		end
	end
end
# Games that wait for a key at the title (Re:Union, Indigo): A pressed now and then until the test takes over.
# At the first frame, when the game has its scripts: some (Uranium, Fire Ash) keep the
# method found under Input.trigger? while they load, and would call this one without end.
module QA
	class << self
		alias_method :hook_before_press, :hook
		def hook(*a, &b)
			press_at_title unless @press_ready
			hook_before_press(*a, &b)
		end

		def press_at_title
			@press_ready = true
			Input.singleton_class.prepend(Module.new {
				define_method(:trigger?) { |b, *r| (!$qa_started && $qa_pre_frames.to_i % 20 == 10 && (b == 13 || b == :C || (Input.const_defined?(:USE) && b == Input::USE))) || super(b, *r) }
			})
		end
	end
end

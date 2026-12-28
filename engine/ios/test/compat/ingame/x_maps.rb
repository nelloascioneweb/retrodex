class << Graphics
	alias_method :qa_snap, :snap_to_bitmap
end
module QA
	# run only once the first scene is running: everything is loaded by then
	class << self
		alias_method :hook0, :hook
		def hook
			return if $qa_started || (CFG[:scene] && $scene.nil?)
			hook0
		end
	end
	def self.setup_game
		# no blocking popups
		$qa_tour = true
		Dir.mkdir(File.join(OUT, 'shots')) unless File.directory?(File.join(OUT, 'shots'))
		Object.class_eval do
			def pbPrintException(e); raise e if e.class.name == "QA::Stop"; QA.log('errors', "#{$qa_where} PRINTEXC #{QA.err(e)}"); end
			def print(*a); QA.log('errors', "#{$qa_where} PRINT #{a.join(' ')[0, 300]}"); end
			def p(*a); QA.log('errors', "#{$qa_where} P #{a.map(&:inspect).join(' ')[0, 300]}"); a[0]; end
			def pbMessage(*a, &b); QA.log('errors', "#{$qa_where} MSG #{a[0].to_s[0, 300]}"); 0; end unless $qa_real_msg
		end
		if defined?(Kernel.pbMessage) && !$qa_real_msg
			Kernel.define_singleton_method(:pbMessage) { |*a, &b| QA.log('errors', "#{$qa_where} KMSG #{a[0].to_s[0, 300]}"); 0 }
		end
		Interpreter.class_eval do
			alias_method :qa_iupdate, :update
			def update; $qa_tour ? nil : qa_iupdate; end
		end
		Object.class_eval { def pbGetTimeNow; Time.local(2026, 6, 15, 12, 0, 0); end }
		log('cur', 'setup new game')
		Graphics.transition(0)
		log('cur', 'setup new game: objects')
		if defined?(Game) && Game.respond_to?(:start_new)
			Game.start_new
		else
			reb = %w[reborn rejuvenation].include?(CFG[:game])
			mk = lambda { |*names| n = names.find { |x| Object.const_defined?(x) }; n && Object.const_get(n).new }
			$game_temp = Game_Temp.new; $PokemonTemp = mk.call(:PokemonTemp)
			$PokemonSystem ||= mk.call(:PokemonSystem) if !reb
			$game_system = Game_System.new; $game_switches = Game_Switches.new
			$game_variables = Game_Variables.new; $game_self_switches = Game_SelfSwitches.new
			$game_screen = Game_Screen.new; $game_player = Game_Player.new
			log('cur', 'setup new game: items')
			# Not for This Gym of Mine 4.2.3: there readItemList runs for minutes
			# (the game loads its items itself when needed).
			$ItemData = readItemList('Data/items.dat') unless $ItemData || reb || CFG[:game] == 'tgom' || !Object.private_method_defined?(:readItemList) || !File.exist?('Data/items.dat')
			log('cur', 'setup new game: metadata')
			$PokemonMap = mk.call(:PokemonMapMetadata); $PokemonGlobal = mk.call(:PokemonGlobalMetadata)
			$PokemonStorage = mk.call(:PokemonStorage); $PokemonEncounters = mk.call(:PokemonEncounters)
			($PokemonTemp.begunNewGame = true) rescue nil
			if reb
				$PokemonBag ||= PokemonBag.new
				$Trainer ||= PokeBattle_Trainer.new('QA', $cache.trainertypes.keys.first)
				$MapFactory = PokemonMapFactory.new; sys = $cache.RXsystem
				$MapFactory.setup(sys.start_map_id)
			else
				$PokemonBag ||= mk.call(:PokemonBag)
				log('cur', 'setup new game: map factory')
				sys = $data_system = (Object.private_method_defined?(:pbLoadRxData) ? pbLoadRxData('Data/System') : load_data('Data/System.rxdata'))
				$MapFactory = PokemonMapFactory.new(sys.start_map_id)
			end
			log('cur', 'setup new game: player')
			$game_player.moveto(sys.start_x, sys.start_y); $game_player.refresh
			log('cur', 'setup new game: autoplay')
			$game_map.autoplay; $game_map.update
			$scene = Scene_Map.new
		end
		log('cur', 'setup player')
		begin
			pl = $player || $Trainer
			pbChangePlayer(CFG[:pl] || 0) if !pl || CFG[:pl]
			if !($player || $Trainer)
				# The name screen (the letter grid on the phone) would wait for
				# a player: the name is given straight away.
				Object.class_eval { alias_method :qa_enter_name, :pbEnterPlayerName; def pbEnterPlayerName(*a); 'QA'; end } if Object.private_method_defined?(:pbEnterPlayerName) || Object.method_defined?(:pbEnterPlayerName)
				pbTrainerName('QA')
			end
		rescue Exception => e
			log('errors', "pbChangePlayer #{err(e)}")
		end
		log('cur', 'setup scene')
		$scene = Scene_Map.new unless $scene.is_a?(Scene_Map)
		$scene.createSpritesets
		Graphics.transition(0)
		frames(3)
	end
	def self.frames(n)
		n.times { Graphics.qa_update; Input.update; $scene.updateMaps; $game_system.update; $game_screen.update; $scene.updateSpritesets }
		Graphics.qa_update
	end
	def self.shot(name)
		b = Graphics.qa_snap
		w = b.width; h = b.height
		s = Bitmap.new(w / 2, h / 2); s.stretch_blt(s.rect, b, b.rect)
		s.to_file(File.join(OUT, "shots/#{name}.png"))
		s.dispose; b.dispose
	end
	def self.sprite_state(sp)
		b = sp.bitmap
		return 'nobitmap' if !b || b.disposed?
		r = sp.src_rect
		return "rect0 #{r.x},#{r.y},#{r.width},#{r.height} bmp #{b.width}x#{b.height}" if r.width <= 0 || r.height <= 0 || r.x >= b.width || r.y >= b.height
		x = r.x
		while x < [r.x + r.width, b.width].min
			y = r.y
			while y < [r.y + r.height, b.height].min
				return nil if b.get_pixel(x, y).alpha > 0
				y += 2
			end
			x += 2
		end
		"blank bmp #{b.width}x#{b.height}"
	end
	def self.tour_map(id)
		m = load_data(format('Data/Map%03d.rxdata', id))
		evs = m.events.values.select { |e| e.pages.any? { |pg| pg.graphic.character_name.to_s != '' || pg.graphic.tile_id > 0 } }
		pts = evs.map { |e| [e.x, e.y] }
		pts = [[m.width / 2, m.height / 2]] if pts.empty?
		shots = []
		while pts.any? && shots.length < (CFG[:shots] || 15)
			best = pts.max_by { |x, y| pts.count { |a, b| (a - x).abs <= 7 && (b - y).abs <= 5 } }
			shots << best
			pts = pts.reject { |a, b| (a - best[0]).abs <= 7 && (b - best[1]).abs <= 5 }
		end
		todo = {}
		shots.each_with_index do |(x, y), i|
			if i == 0
				$game_temp.player_new_map_id = id; $game_temp.player_new_x = x; $game_temp.player_new_y = y
				$game_temp.player_new_direction = 2
				$scene.transfer_player
				$game_temp.transition_processing = false
				Graphics.transition(0)
			else
				$game_player.moveto(x, y)
			end
			frames(i == 0 ? (CFG[:fr] || 4) : 3)
			shot(format('%04d_%d', id, i)) if i < (CFG[:pics] || 2)
			ss = $scene.spriteset
			cs = ss.instance_variable_get(:@character_sprites) || []; cs = cs.values if cs.is_a?(Hash)
			cs.each do |sp|
				c = (sp.character rescue nil)
				next if !c || c.character_name.to_s == '' || c == $game_player || todo[c.id] == true
				next if c.screen_x < -16 || c.screen_y < -16 || c.screen_x > Graphics.width + 16 || c.screen_y > Graphics.height + 48
				st = sprite_state(sp)
				todo[c.id] = st ? "ev#{c.id}\t#{c.character_name}\t#{st}" : true
			end
		end
		todo.each_value { |v| log('sprites', "Map#{format('%03d', id)} #{v}") if v != true }
		log('maps', "#{id}\t#{m.width}x#{m.height}\t#{$game_map.map_id}\tpos #{shots.length} sprite #{todo.length}/#{m.events.length} pl #{$game_player.character_name}\tbgm #{($game_system.playing_bgm.name rescue nil)}")
	end
	def self.part_chars
		names = {}
		map_ids.each do |id|
			load_data(format('Data/Map%03d.rxdata', id)).events.each do |eid, e|
				e.pages.each { |pg| n = pg.graphic.character_name.to_s; names[n] ||= "Map#{id} ev#{eid}" if n != '' }
			end
		end
		names.each do |n, w|
			begin
				ab = AnimatedBitmap.new('Graphics/Characters/' + n, 0); b = ab.bitmap
				r = nil
				if !b || b.disposed? then r = 'nobitmap'
				else
					r = 'blank'
					(0...b.width).step(2) { |x| (0...b.height).step(2) { |y| (r = nil; break) if b.get_pixel(x, y).alpha > 0 }; break if !r }
					r = "#{r} #{b.width}x#{b.height}" if r
				end
				log('chars', "#{n}\t#{w}\t#{r}") if r
				ab.dispose
			rescue Exception => e
				log('chars', "#{n}\t#{w}\tEXC #{err(e)}")
			end
		end
		log('chars', "# unici #{names.length}")
	end
	def self.part_maps
		setup_game
		Dir.mkdir(File.join(OUT, 'shots')) unless File.directory?(File.join(OUT, 'shots'))
		ids = map_ids
		ids = ids.select { |i| i >= CFG[:from] } if CFG[:from]
		ids = ids[0, CFG[:max]] if CFG[:max]
		ids = CFG[:only] if CFG[:only]
		ids.each do |id|
			$qa_where = format('Map%03d', id)
			log('cur', id)
			begin
				tour_map(id)
			rescue Exception => e
				log('errors', "#{$qa_where} EXC #{err(e)}")
			end
		end
	end
end

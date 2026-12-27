# One test for every game: walking, map change, a battle, the menus. Counts the drawing work of
# each frame and estimates its cost on an iPhone from what single calls were measured to cost there.
module QA
	# ms of a call, measured on an iPad 2022 (A14) and an iPhone 14, the higher value of each: the time
	# of the graphics card hides in the wait for the screen, so the sums are too low rather than too high.
	W = { copy: 0.010, empty: 0.035, turn: 0.060, stretch: 0.015, new: 0.035, letter: 0.037, look: 0.003, read_small: 1.4, read_large: 12.7, read_all: 1.2, fill: 0.010, pixel: 0.007, hue: 0.6 }
	COPIES = 300; NEWS = 4 # in one frame: over these it is counted as heavy too
	class << self
		attr_accessor :u_on
		def u_add(kind, ms, n = 1)
			@u_ms += ms; @u_n[kind] += n
			l = caller_locations(2, 14).find { |x| x.path !~ /pre\.rb/ }
			k = l ? "#{l.path.sub(/^.*[\/\\]/, '')}:#{l.lineno} #{l.label}" : 'preload'
			s = (@u_where[k] ||= [0.0, Hash.new(0)]); s[0] += ms; s[1][kind] += n
		end
		# a picture is drawn on: its pixels in memory are no longer good, and the target may change
		def u_draw(b, kind, ms)
			return unless u_go?
			b.instance_variable_set(:@u_dirty, true) unless kind == :pixel # the engine changes the point in memory too
			(ms += W[:turn]; @u_n[:turn] += 1) if @u_last && @u_last != b.object_id
			@u_last = b.object_id
			u_add(kind, ms)
		end
		def u_go?; @u_on && (!@u_auto || @auto); end
		def u_read(b, all = false)
			return unless u_go?
			return u_add(:look, W[:look]) unless b.instance_variable_get(:@u_dirty)
			b.instance_variable_set(:@u_dirty, false)
			large = b.width * b.height > 100_000
			u_add(large ? :read_large : :read_small, all && !large ? W[:read_all] : W[large ? :read_large : :read_small])
		end
		def u_hook
			return if @u_hooked
			@u_hooked = true
			Bitmap.send(:prepend, Module.new {
				define_method(:initialize) { |*a| super(*a); QA.u_add(:new, W[:new] * [width * height / 36864.0, 0.3].max) if QA.u_go? && a.size > 1; @u_empty = Graphics.frame_count }
				define_method(:initialize_copy) { |o| super(o); QA.u_add(:new, W[:new] * [width * height / 36864.0, 0.3].max + W[:copy]) if QA.u_go? }
				%i[blt stretch_blt].each { |k| define_method(k) { |*a, &b| QA.u_draw(self, :copy, k == :stretch_blt ? W[:stretch] : @u_empty == Graphics.frame_count ? W[:empty] : W[:copy]); super(*a, &b) } }
				%i[fill_rect clear hue_change gradient_fill_rect clear_rect blur].each { |k| next unless Bitmap.method_defined?(k); define_method(k) { |*a, &b| next super(*a, &b) if k == :hue_change && a[0].to_i % 360 == 0; QA.u_draw(self, :fill, k == :hue_change ? W[:hue] * width * height / 36864.0 : W[:fill]); @u_empty = Graphics.frame_count if k == :clear; super(*a, &b) } }
				define_method(:set_pixel) { |*a| QA.u_draw(self, :pixel, W[:pixel]); super(*a) }
				define_method(:draw_text) { |*a| t = a.find { |x| x.is_a?(String) }.to_s; (QA.u_draw(self, :text, W[:letter] * t.size); QA.u_letters(t.size)) if QA.u_go?; super(*a) }
				%i[get_pixel raw_data].each { |k| next unless Bitmap.method_defined?(k); define_method(k) { |*a, &b| QA.u_read(self, k == :raw_data); super(*a, &b) } } })
			class << Graphics; alias_method :qa_u_update, :update; def update(*a); r = qa_u_update(*a); QA.u_frame; r; end; end
		end
		def u_letters(n); @u_n[:letters] += n; end
		def u_frame
			return unless u_go?
			@u_top = [@u_ms, @u_map] if @u_ms > (@u_top ||= [0, nil])[0]
			@u_fr << @u_ms; @u_ms = 0.0
			c, w = @u_n[:copy], @u_n[:new]
			(@u_many += 1) if c - @u_c > COPIES || w - @u_w > NEWS
			@u_mc = [@u_mc, c - @u_c].max; @u_mw = [@u_mw, w - @u_w].max; @u_c = c; @u_w = w
		end
		# least: with fewer frames the part did not really run
		def u_part(name, least, auto = false)
			@u_auto = auto; @u_many = @u_mc = @u_mw = @u_c = @u_w = 0; moved = nil
			@u_ms = 0.0; @u_top = [0, nil]; @u_n = Hash.new(0); @u_where = {}; @u_fr = []; @u_last = nil
			log('cur', "uno #{name}"); why = nil
			begin
				@u_on = true; moved = yield
			rescue Stop
			rescue Exception => e
				why = err(e)[0, 200]
			ensure
				@u_on = false; $qa_dir = nil
			end
			budget = 1000.0 / ($qa_u_rate || 40)
			v = @u_fr.sort; n = v.size
			why ||= "only the first #{moved} squares" if moved.is_a?(Integer) && moved < 8
			why ||= "only #{n} frames" if n < least
			mean = n > 0 ? v.sum / n : 0; over = v.count { |x| x > budget }
			bad = why ? 'NON PARTITA' : ((name == 'cambio' ? (v[-1] || 0) > budget * 4 : mean > budget / 2 || over * 20 > n || @u_many * 20 > n) ? 'PESANTE' : 'ok')
			log('uno', format("%s\t%s\t%d\t%.2f\t%.2f\t%.1f\t%d\t%d/%d/%d\t%s\t%s", name, bad, n, mean, n > 0 ? v[n * 95 / 100] : 0, v[-1] || 0, over, @u_many, @u_mc, @u_mw, @u_n.map { |k, c| "#{k} #{format('%.1f', c.to_f / [n, 1].max)}" }.join(' ') + (name == 'cambio' ? " peggiore mappa #{@u_top[1]}" : ''), why))
			@u_where.sort_by { |_, s| -s[0] }.take(bad == 'ok' ? 3 : 10).each { |k, s| log('uno', format("  %.2f ms a frame\t%s\t%s", s[0] / [n, 1].max, k, s[1].map { |a, c| "#{a} #{format('%.1f', c.to_f / [n, 1].max)}" }.join(' '))) }
		end
		def u_walk(dirs, count)
			$game_player.instance_variable_set(:@through, true)
			seen = {}
			count.times { |i| seen[[$game_map.map_id, $game_player.x, $game_player.y]] = 1; $qa_dir = dirs[(i / 60) % dirs.size]; Graphics.update; Input.update; $scene.update }
			seen.size
		end
		def u_clear
			$scene = Scene_Map.new unless $scene.is_a?(Scene_Map)
			($scene.disposeSpritesets rescue nil); $scene.createSpritesets
			%i[in_battle= in_menu=].each { |m| $game_temp.send(m, false) if $game_temp.respond_to?(m) }
			u_hud
			Graphics.transition(0); Graphics.brightness = 255 rescue nil
		rescue Exception => e
			log('uno', "  pulizia: #{err(e)[0, 160]}")
		end
		def u_hud; $scene.instance_variable_set(:@soar_window, Window_Soar_HUD.new) if defined?(Window_Soar_HUD); end # Insurgence makes it when its map starts
		def part_uno
			setup_game; no_save; u_hud
			Object.class_eval { def pbConvertDex(*a); end }
			$game_switches[NEW_VERSION_SWITCH] = true if defined?(NEW_VERSION_SWITCH) # Uranium: else it starts over on every frame
			$qa_u_rate = Graphics.frame_rate
			$Trainer ||= PokeBattle_Trainer.new('QA', 0) if defined?(PokeBattle_Trainer)
			srand(1); u_hook
			Input.singleton_class.prepend(Module.new { %i[dir4 dir8].each { |m| define_method(m) { $qa_dir || super() } } })
			quiet = Module.new { def pbBattleOnStepTaken(*a); end; def pbOnStepTaken(*a); end }
			Object.class_eval { def pbBattleOnStepTaken(*a); end }
			maps = map_ids.map { |i| m = load_data(format('Data/Map%03d.rxdata', i)) rescue next; [i, m.width, m.height] }.compact.sort_by { |m| -m[1] * m[2] }
			big, other = maps[0], maps[maps.size / 4]
			go = lambda { |m| $game_temp.player_new_map_id = m[0]; $game_temp.player_new_x = m[1] / 2; $game_temp.player_new_y = m[2] / 2; $game_temp.player_new_direction = 2; $scene.transfer_player; $game_temp.transition_processing = false; Graphics.transition(0) }
			(go[big] rescue log('uno', "  mappa #{big[0]}: #{err($!)[0, 160]}"))
			u_part("camminata", 400) { u_walk([6, 2, 4, 8], 480) }
			u_part("cambio", 60) { [other, maps[maps.size / 2], maps[maps.size / 3], maps[maps.size / 6], other, big].each { |m| @u_map = m[0]; go[m]; u_walk([6], 15) }; nil }
			u_clear
			hook_input
			trainer.party.clear; trainer.party << make((defined?(PBSpecies) && !PBSpecies.const_defined?(:MEWTWO)) ? PBSpecies.constants.find { |c| PBSpecies.const_get(c) == 3 } : :MEWTWO, 60)
			%i[SUBSTITUTE DOUBLETEAM PSYCHIC TACKLE].each_with_index { |k, i| trainer.party[0].moves[i] = defined?(Pokemon::Move) ? Pokemon::Move.new(k) : PBMove.new(PBMoves.const_get(k)) }
			foe = (defined?(PBSpecies) && !PBSpecies.const_defined?(:SNORLAX)) ? PBSpecies.constants.find { |c| PBSpecies.const_get(c) == 6 } : :SNORLAX
			$qa_real_msg = true
			u_part("menu", 200, true) { drive('menu', '..' + 'C...*DD.C...*BB..BB..' * 6, 500, step: 6) { 40.times { $scene.call_menu; Graphics.update }; :chiuso } }
			u_clear
			u_part("lotta", 500, true) { drive('lotta', 'C..C..D..C..R..C..', 900, loop: true, step: 8, every: 300) { wild(foe, 60) } }
			u_clear
			# The badge turning around ("Fancy Badges"), in the games that have it.
			scene = %i[__pointsystem_renderBadgeAnimation renderBadgeAnimation].find { |m| Object.private_method_defined?(m) || Object.method_defined?(m) }
			badge = (0..15).find { |i| pbResolveBitmap("Graphics/Transitions/getBadge#{i}") } rescue nil
			u_part("medaglia", 200) { send(scene, badge); nil } if scene && badge
			File.write("#{OUT}/done.txt", 'x')
		end
	end
end
module QA
	class << self
		alias_method :shot_u, :shot
		def shot(n); on, @u_on = @u_on, false; shot_u(n); ensure @u_on = on; end
	end
end
# A first start without the language question, which would stop the scripts from being read.
$RGSS_SCRIPTS.each { |x| next unless x.is_a?(Array) && x[3].is_a?(String) && x[3].include?('def pbChooseLanguage')
	t = x[3].gsub(/=[ \t]*pbChooseLanguage\b[ \t]*(?:\([^)\n]*\))?/, '= 0').gsub(/^([ \t]*)pbChooseLanguage\(true\)/, '\1nil'); (QA.log('lingua', x[1].to_s); x[3] = t) if t != x[3] }

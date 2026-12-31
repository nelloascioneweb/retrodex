# Pokemon Orre: the three maps of the Tin Tower stand on tiles the game's own
# picture does not have, drawn by the corrections. Without them the ground is
# black, and nothing else in the round would say so.
module QA
	class << self
		alias_method :tour_any_map, :tour_map
		def tour_map(id)
			tower if !@tower && defined?(QARound)
			tour_any_map(id)
		end

		def tower
			@tower = true
			black = [[181, 15, 21], [182, 14, 20], [183, 15, 14]].map do |id, x, y|
				tour_any_map(id)
				$game_player.moveto(x, y)
				frames(3)
				b = Graphics.qa_snap
				s = Bitmap.new(32, 24)
				s.stretch_blt(s.rect, b, b.rect)
				dark = (0...32).to_a.product((0...24).to_a).count { |i, j| c = s.get_pixel(i, j); [c.red, c.green, c.blue].max < 8 }
				[s, b].each(&:dispose)
				dark * 100 / 768
			end
			QARound.note('info', "tower: black, in hundredths: #{black.join(' ')}")
			QARound.note('step', "tower: #{black.max < 40 ? 'drawn' : 'BLACK'}")
		end
	end
end

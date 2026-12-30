# Pokemon Reminiscencia: an item got for the first time is described on the
# screen until a button is pressed (the game has a switch for it, which its own
# scripts set when they load), and a name is confirmed with A held for two
# frames, which these trials never do. The battle's menus slide in: B, pressed
# in the usual trials, closed them again before a move was chosen.
# The shop's list is kept by the trainer: what is passed to it are the seller's
# words.
RetrodexControls.define_singleton_method(:confirm_text?) { Input.trigger?(Input::C) }
module QA
	class << self
		alias_method :setup_described, :setup_game
		def setup_game
			setup_described
			$noShowDesc = true
			$PokemonSystem.battlestyle = 1
		end

		# Only the part "play" has it.
		if method_defined?(:drive)
			alias_method :drive_usual, :drive
			def drive(name, keys, *rest, **more, &block)
				keys = 'CC......' if name =~ /\A(?:wild|trainer)_/
				drive_usual(name, keys, *rest, **more, &block)
			end
		end
	end

	module ShopList
		def pbPokemonMart(list = nil, *rest)
			return super unless list.is_a?(Array)
			$Trainer.shopItems = list
			super(nil, *rest)
		end
	end
	Object.prepend(ShopList)
end

# Pokemon Reminiscencia: an item got for the first time is described on the
# screen until a button is pressed (this is the game's own switch for it), and
# a name is confirmed with A held for two frames, which these trials never do.
$noShowDesc = true
RetrodexControls.define_singleton_method(:confirm_text?) { Input.trigger?(Input::C) }

# Uranium asks for the language in a screen of its own, while its scripts load,
# that the confirm button alone never leaves: English, its first language.
$RGSS_SCRIPTS.each do |s|
	next unless s.is_a?(Array) && s[3].is_a?(String) && s[3].include?('pbChooseLanguage(true)')
	s[3] = s[3].sub('pbChooseLanguage(true)', '($PokemonSystem.language = 0; pbLoadMessages("Data/" + LANGUAGES[0][1]))')
end

# Its title only offers a game that was begun from there: the save is made at the
# first map, not only by the round of the maps.
QARound::SAVE_AT_START = true

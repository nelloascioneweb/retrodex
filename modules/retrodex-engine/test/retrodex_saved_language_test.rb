# Tests for a saved language that the game does not have (win32_wrap.rb, section
# retrodex-saved-language).
# Run: ruby modules/retrodex-engine/test/retrodex_saved_language_test.rb
require "minitest/autorun"

module System
  def self.puts(line); (@lines ||= []) << line; end
  def self.lines; @lines ||= []; end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD, encoding: "UTF-8")[/^# >>> retrodex-saved-language.*?^# <<< retrodex-saved-language$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)

class RetrodexSavedLanguageTest < Minitest::Test
  LANGUAGES = [["English", "messages.dat"], ["Deutsch", "german.dat"]]
  module Settings; LANGUAGES = [["English", "messages.dat"], ["Italiano", "ita.dat"]]; end
  Options = Struct.new(:language)

  # How Essentials writes it: old games, and those with Settings.
  OLD = 'pokemonSystem = options; "Data/"+LANGUAGES[pokemonSystem.language][1]'
  NEW = '$PokemonSystem = options; "Data/" + Settings::LANGUAGES[$PokemonSystem.language][1]'

  # Reborn and Desolation, and GS Vitro's saves.
  CHAIN = '$idk = { settings: options }; pbLoadMessages("Data/"+LANGUAGES[$idk[:settings].language][1])'
  VARIABLE = "value = options.language\npbLoadMessages(\"Data/\" + LANGUAGES[value][1])"

  def pbLoadMessages(file) = file

  def file(src, language)
    options = Options.new(language)
    [eval(RetrodexSavedLanguage.fix(src)), options]
  end

  def setup
    System.lines.clear
    RetrodexSavedLanguage.instance_variable_set(:@told, nil)
  end

  def test_the_original_game_closes
    options = Options.new(9)
    assert options
    assert_raises(NoMethodError) { eval(OLD) }
    assert_raises(NoMethodError) { eval(NEW) }
    assert_raises(NoMethodError) { eval(CHAIN) }
    assert_raises(NoMethodError) { eval(VARIABLE) }
  end

  def test_a_language_of_the_game_is_kept
    assert_equal "Data/german.dat", file(OLD, 1)[0]
    assert_equal "Data/ita.dat", file(NEW, 1)[0]
    assert_equal "Data/messages.dat", file(OLD, 0)[0]
    assert_empty System.lines
  end

  def test_a_missing_language_is_the_first_one_and_the_choice_stays
    [OLD, NEW, CHAIN, VARIABLE].each do |src|
      text, options = file(src, 9)
      assert_equal "Data/messages.dat", text
      assert_equal 9, options.language
    end
    assert_equal 1, System.lines.length
  end

  def test_other_code_is_left_alone
    ['LANGUAGES.length>=2', 'LANGUAGES[i][0]', 'name = LANGUAGES[i][1]', '# pbLoadMessages(LANGUAGES[value][1])', 'LANGUAGES[x.language] = 1', 'MY_LANGUAGES[x.language]', "pbChooseLanguage", nil].each do |src|
      assert_nil RetrodexSavedLanguage.fix(src)
    end
  end
end

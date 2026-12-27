# Tests the retrodex-typing section of the preload (iPhone and iPad): letters
# are not lost when a game asks for the keyboard on every frame.
# Run: ruby modules/retrodex-engine/test/retrodex_typing_test.rb
require 'minitest/autorun'

PRELOAD = File.expand_path('../android/src/main/assets/retrodex/win32_wrap.rb', __dir__)
SECTION = File.read(PRELOAD)[/^# >>> retrodex-typing.*?^# <<< retrodex-typing$/m] or raise 'retrodex-typing not found'

class RetrodexTypingTest < Minitest::Test
  # As in the engine: turning it on or off empties the letters not read yet.
  def load_on(platform, desktop: false)
    Object.send(:remove_const, :Input) if Object.const_defined?(:Input)
    Object.const_set(:Input, Module.new do
      class << self
        attr_reader :text_input
        attr_accessor :letters, :requests
        def text_input=(on)
          @text_input = on
          @letters = ''
          @requests = @requests.to_i + 1
        end
      end
    end)
    $RETRODEX_DESKTOP = desktop
    old, verbose, $VERBOSE = RUBY_PLATFORM, $VERBOSE, nil
    Object.const_set(:RUBY_PLATFORM, platform)
    eval(SECTION, TOPLEVEL_BINDING, PRELOAD)
  ensure
    Object.const_set(:RUBY_PLATFORM, old)
    $VERBOSE = verbose
    $RETRODEX_DESKTOP = nil
  end

  def test_letters_stay_when_the_keyboard_is_asked_again
    load_on('arm64-darwin')
    Input.text_input = true
    Input.letters = 'c'
    Input.text_input = true
    assert_equal 'c', Input.letters
    assert_equal 1, Input.requests
  end

  def test_it_closes_and_opens_again
    load_on('arm64-darwin')
    Input.text_input = true
    Input.text_input = false
    refute Input.text_input
    Input.text_input = true
    assert Input.text_input
    assert_equal 3, Input.requests
  end

  def test_elsewhere_nothing_changes
    [['aarch64-linux-android', false], ['arm64-darwin', true]].each do |platform, desktop|
      load_on(platform, desktop: desktop)
      2.times { Input.text_input = true }
      assert_equal 2, Input.requests
    end
  end
end

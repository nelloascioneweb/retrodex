# Tests for retrodex-old-presses (win32_wrap.rb): presses made while a game does
# not read the buttons.
# Run: ruby modules/retrodex-engine/test/retrodex_old_presses_test.rb
require "minitest/autorun"

# The engine's side, as in engine/patches/0009-keyboard-taps-between-frames.patch:
# one key for each button.
module Input
  C = 13
  B = 12
  class << self
    attr_accessor :updates

    def reset
      @held = {}
      @taps = Hash.new(0)
      @shown = {}
      @now = {}
      @old = {}
      @updates = 0
    end

    def down(b); @held[b] = true; @taps[b] += 1; end
    def up(b); @held.delete(b); end
    def tap(b); down(b); up(b); end

    def update
      @updates += 1
      @old = @now
      @now = {}
      [B, C].each do |b|
        if @held[b]
          @taps[b] = 0
          @now[b] = true
          @shown[b] = false
        elsif @shown[b]
          @shown[b] = false
        elsif @taps[b] > 0
          @taps[b] -= 1
          @now[b] = @shown[b] = true
        end
      end
    end

    def press?(b); @now[b] ? true : false; end
    def trigger?(b); @now[b] && !@old[b] ? true : false; end
    def repeat?(b); trigger?(b); end
    def raw_key_states; [B, C].map { |b| @now[b] ? true : false }; end

    alias_method(:retrodex_native_update, :update)
    def update; RetrodexOldPresses.update; end
  end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-old-presses.*?^# <<< retrodex-old-presses$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)

class RetrodexOldPressesTest < Minitest::Test
  def setup
    Input.reset
    3.times { frame }
  end

  def pause(n = 10); n.times { RetrodexOldPresses.frame }; end

  # One picture and one reading of the buttons, as a game does.
  def frame(b = Input::C)
    RetrodexOldPresses.frame
    Input.update
    Input.trigger?(b)
  end

  def seen(n = 12, b = Input::C); Array.new(n) { frame(b) }.count(true); end

  def test_quick_taps_are_all_seen
    3.times { Input.tap(Input::C) }
    assert_equal 3, seen
  end

  def test_presses_made_in_a_pause_are_not_seen
    pause; 5.times { Input.tap(Input::C) }; pause
    assert_equal 0, seen
  end

  def test_a_key_still_held_after_the_pause_counts_once
    pause; Input.down(Input::C)
    assert frame
    assert Input.press?(Input::C)
    assert Input.repeat?(Input::C)
    assert Input.trigger?(:C)
    refute Input.trigger?(Input::B)
    assert_equal 0, seen
  end

  def test_held_key_and_old_presses_of_another
    pause; 4.times { Input.tap(Input::B) }; Input.down(Input::C)
    assert frame
    refute Input.press?(Input::B)
    assert_equal 0, seen(12, Input::B)
  end

  def test_a_key_held_since_before_the_pause_is_not_new
    Input.down(Input::C)
    assert frame
    pause
    refute frame
    assert Input.press?(Input::C)
  end

  def test_a_short_wait_keeps_the_tap
    Input.tap(Input::C)
    pause(RetrodexOldPresses::FRAMES - 1)
    assert frame
  end

  def test_presses_after_the_pause_are_seen
    pause; Input.tap(Input::C); frame
    Input.tap(Input::C)
    assert_equal 1, seen
  end

  def test_nothing_more_is_asked_when_no_key_is_down
    pause; n = Input.updates; frame
    assert_equal n + 1, Input.updates
  end

  def test_the_most_presses_the_engine_keeps
    pause; 255.times { Input.tap(Input::C) }
    assert_equal 0, seen
  end
end

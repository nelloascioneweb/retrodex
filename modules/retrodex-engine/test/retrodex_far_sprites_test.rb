# Tests for the characters far off the screen (win32_wrap.rb, section retrodex-far-sprites).
# Run: ruby modules/retrodex-engine/test/retrodex_far_sprites_test.rb
require "minitest/autorun"

module System
  LOG = []
  def self.puts(s) LOG << s.to_s end
end
module Graphics
  def self.width; 512; end
  def self.height; 384; end
  def self.update; :done; end
end
class Scene_Map; end
class Game_Character
  attr_accessor :screen_x, :screen_y, :animation_id, :character_name
  def initialize(x, y)
    @screen_x, @screen_y, @animation_id, @character_name = x, y, 0, "npc"
  end
end
class Game_Event < Game_Character; end
class Game_Player < Game_Character; end
Rect = Struct.new(:width, :height)
View = Struct.new(:ox, :oy)
class Sprite_Character
  attr_reader :character, :updates, :x
  attr_accessor :viewport, :src_rect, :effect
  def initialize(character)
    @character, @updates, @src_rect = character, 0, Rect.new(32, 48)
    update
  end
  def zoom_x; 1.0; end
  def zoom_y; 1.0; end
  def effect?; !!@effect; end
  def update
    @updates += 1
    @x = @character.screen_x
  end
  # As many games do, after the class: over a prepended module it would not end.
  alias shadow_update update
  def update; shadow_update; end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-far-sprites.*?^# <<< retrodex-far-sprites$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)
RetrodexFarSprites.run
Graphics.update
raise "changed before the map" if Sprite_Character.ancestors.include?(RetrodexFarSprites::Picture)
$scene = Scene_Map.new
raise "Graphics.update lost its answer" unless Graphics.update == :done

class RetrodexFarSpritesTest < Minitest::Test
  def setup
    RetrodexFarSprites.instance_variable_set(:@off, false)
    System::LOG.clear
  end

  # How many of the next frames update the picture.
  def updates(sprite, frames = 10)
    before = sprite.updates
    frames.times { sprite.update }
    sprite.updates - before
  end

  def settled(char)
    Sprite_Character.new(char).tap { |s| 3.times { s.update } }
  end

  def test_on_the_screen
    assert_equal 10, updates(settled(Game_Event.new(200, 200)))
  end

  def test_just_outside
    [[-100, 200], [600, 200], [200, -100], [200, 480]].each { |x, y| assert_equal 10, updates(settled(Game_Event.new(x, y))) }
  end

  def test_far_on_every_side
    [[-900, 200], [1500, 200], [200, -900], [200, 1500]].each { |x, y| assert_equal 0, updates(settled(Game_Event.new(x, y))) }
  end

  def test_player_always
    assert_equal 10, updates(settled(Game_Player.new(3000, 200)))
  end

  def test_waits_out_of_sight_and_comes_back
    char = Game_Event.new(200, 200)
    sprite = settled(char)
    char.screen_x = 2000
    assert_equal 1, updates(sprite)
    assert_equal 2000, sprite.x
    char.screen_x = 300
    assert_equal 1, updates(sprite, 1)
    assert_equal 300, sprite.x
  end

  def test_animation_goes_on
    char = Game_Event.new(3000, 200)
    sprite = settled(char)
    char.animation_id = 5
    assert_equal 10, updates(sprite)
    char.animation_id = 0
    sprite.effect = true
    assert_equal 10, updates(sprite)
  end

  def test_other_picture
    char = Game_Event.new(3000, 200)
    sprite = settled(char)
    char.character_name = "ship"
    assert_equal 2, updates(sprite) # the new picture, then once more to settle
  end

  def test_large_picture_reaches_the_screen
    sprite = settled(Game_Event.new(900, 200))
    assert_equal 0, updates(sprite)
    sprite.src_rect = Rect.new(640, 640)
    assert_equal 10, updates(sprite)
  end

  def test_view_moved
    sprite = settled(Game_Event.new(900, 200))
    sprite.viewport = View.new(600, 0)
    assert_equal 10, updates(sprite)
  end

  def test_game_made_differently
    char = Game_Event.new(3000, 200)
    sprite = settled(char)
    def char.screen_x; raise NoMethodError, "no map"; end
    assert_raises(NoMethodError) { sprite.update } # the game's own error, not hidden
    def char.screen_x; 3000; end
    assert_equal 5, updates(sprite, 5)
    assert_equal 1, System::LOG.size
  end

  # After F12 the scripts write the class again: the plugin's alias must find
  # the game's own method, and the next map puts the module back in front.
  def test_scripts_run_again
    2.times do
      Sprite_Character.class_eval do
        def update; @updates += 1; @x = @character.screen_x; end
        alias shadow_update update
        def update; shadow_update; end
      end
      assert_equal 3, updates(Sprite_Character.new(Game_Event.new(3000, 200)), 3) # not on the map yet
      Graphics.update
      assert_equal 0, updates(settled(Game_Event.new(3000, 200)))
      assert_equal 10, updates(settled(Game_Event.new(200, 200)))
    end
    assert_equal 1, Sprite_Character.ancestors.count(RetrodexFarSprites::Picture)
  end
end

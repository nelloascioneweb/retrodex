# Tests for shadows and reflections of events far off the screen, and for the
# event comments read without a copy (win32_wrap.rb, section retrodex-quiet-events).
# Run: ruby modules/retrodex-engine/test/retrodex_quiet_events_test.rb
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
  attr_accessor :screen_x, :screen_y, :animation_id
  def initialize(x, y)
    @screen_x, @screen_y, @animation_id = x, y, 0
  end
end
class Game_Event < Game_Character
  attr_accessor :trigger
  def always_on_top=(v); @always_on_top = v; end # as RPG Maker: no reader
  def initialize(x, y, trigger = 0)
    super(x, y)
    @trigger, @always_on_top = trigger, false
  end
end
class Game_Player < Game_Character; end
QuietRect = Struct.new(:width, :height)
QuietView = Struct.new(:ox, :oy)
# The event's own picture, as Sprite_Character.
class QuietPicture
  attr_accessor :viewport, :src_rect, :zoom_x, :zoom_y, :gone
  def initialize; @src_rect, @zoom_x, @zoom_y = QuietRect.new(32, 48), 1.0, 1.0; end
  def disposed?; !!@gone; end
end
# As Klein's shadows: the picture, its event and more.
class ShadowSprite
  attr_reader :updates, :x
  def initialize(sprite, event, viewport = nil, map = nil, name = "", dependent = false)
    @rsprite, @event, @updates = sprite, event, 0
    update
  end
  def update
    @updates += 1
    @x = @event.screen_x
  end
end
# As Essentials' reflections, with an alias after the class as Following Pokemon does.
class ReflectedSprite
  attr_reader :updates
  def initialize(sprite, event, viewport = nil)
    @rsprite, @event, @updates = sprite, event, 0
    update
  end
  def update; @updates += 1; true; end
  alias follow_update update
  def update; follow_update; end
end
# Made differently: left as it is.
class OtherShadow
  attr_reader :updates
  def initialize(viewport, event); @event, @updates = event, 0; end
  def update; @updates += 1; end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
SECTION = File.read(PRELOAD)[/^# >>> retrodex-quiet-events.*?^# <<< retrodex-quiet-events\r?$/m] || raise("section not found")
eval(SECTION, TOPLEVEL_BINDING, PRELOAD)
RetrodexQuietEvents.run
Graphics.update
raise "changed before the map" if ShadowSprite.ancestors.include?(RetrodexQuietEvents::Follow)
$scene = Scene_Map.new
raise "Graphics.update lost its answer" unless Graphics.update == :done
Object.const_set(:OtherShadowLater, Class.new(ShadowSprite))

# Essentials' pbEventCommentInput as the games have it (Sevii, v16-v17).
COMMENT_SOURCE = <<'RUBY'
def pbEventCommentInput(*args)
  parameters = []
  list = *args[0].list # Event or event page
  elements = *args[1] # Number of elements
  trigger = *args[2] # Trigger
  return nil if list == nil
  return nil unless list.is_a?(Array)
  for item in list
    next unless item.code == 108 || item.code == 408
    if item.parameters[0] == trigger
      start = list.index(item) + 1
      finish = start + elements
      for id in start...finish
        next if !list[id]
        parameters.push(list[id].parameters[0])
      end
      return parameters
    end
  end
  return nil
end
RUBY
Command = Struct.new(:code, :parameters)
Page = Struct.new(:list)

class RetrodexQuietEventsTest < Minitest::Test
  def setup
    RetrodexQuietEvents.instance_variable_set(:@off, false)
    System::LOG.clear
  end

  def updates(shadow, frames = 10)
    before = shadow.updates
    frames.times { shadow.update }
    shadow.updates - before
  end

  def shadow(char, klass = ShadowSprite, picture = QuietPicture.new)
    klass.new(picture, char).tap { |s| 3.times { s.update } }
  end

  def test_installed_on_both
    assert ShadowSprite.ancestors.include?(RetrodexQuietEvents::Follow)
    assert ReflectedSprite.ancestors.include?(RetrodexQuietEvents::Follow)
    refute OtherShadow.ancestors.include?(RetrodexQuietEvents::Follow)
  end

  def test_on_the_screen
    assert_equal 10, updates(shadow(Game_Event.new(200, 200)))
    assert_equal 10, updates(shadow(Game_Event.new(200, 200), ReflectedSprite))
  end

  def test_just_outside
    [[-100, 200], [600, 200], [200, -100], [200, 480]].each { |x, y| assert_equal 10, updates(shadow(Game_Event.new(x, y))) }
  end

  def test_far_on_every_side
    [[-900, 200], [1500, 200], [200, -900], [200, 1500]].each do |x, y|
      assert_equal 0, updates(shadow(Game_Event.new(x, y)))
      assert_equal 0, updates(shadow(Game_Event.new(x, y), ReflectedSprite))
    end
  end

  def test_waits_out_of_sight_and_comes_back
    char = Game_Event.new(200, 200)
    s = shadow(char)
    char.screen_x = 2000
    assert_equal 1, updates(s)
    assert_equal 2000, s.x
    char.screen_x = 300
    assert_equal 1, updates(s, 1) # right on its first frame back
    assert_equal 300, s.x
  end

  def test_always_moving_events
    [3, 4].each { |t| assert_equal 10, updates(shadow(Game_Event.new(3000, 200, t))) }
    char = Game_Event.new(3000, 200)
    char.always_on_top = true
    assert_equal 10, updates(shadow(char))
    char = Game_Event.new(3000, 200)
    char.animation_id = 4
    assert_equal 10, updates(shadow(char))
  end

  def test_player_always
    assert_equal 10, updates(shadow(Game_Player.new(3000, 200)))
  end

  def test_large_picture_reaches_the_screen
    picture = QuietPicture.new
    s = shadow(Game_Event.new(900, 200), ShadowSprite, picture)
    assert_equal 0, updates(s)
    picture.src_rect = QuietRect.new(640, 640)
    assert_equal 10, updates(s)
    picture.src_rect = QuietRect.new(32, 48)
    picture.zoom_x = 20.0
    assert_equal 10, updates(s)
  end

  def test_view_moved
    picture = QuietPicture.new
    s = shadow(Game_Event.new(900, 200), ShadowSprite, picture)
    picture.viewport = QuietView.new(600, 0)
    assert_equal 10, updates(s)
  end

  def test_picture_gone
    picture = QuietPicture.new
    s = shadow(Game_Event.new(3000, 200), ReflectedSprite, picture)
    picture.gone = true
    assert_equal 10, updates(s) # the game's own update decides
  end

  def test_game_made_differently
    char = Game_Event.new(3000, 200)
    s = shadow(char)
    def char.trigger; raise NoMethodError, "no page"; end
    assert_equal 5, updates(s, 5)
    assert_equal 1, System::LOG.size
    assert_includes System::LOG[0], "far shadows updated too"
  end

  def comments(fixed)
    src = fixed ? RetrodexQuietEvents.fix(COMMENT_SOURCE) : COMMENT_SOURCE
    Object.new.tap { |o| o.instance_eval(src) }
  end

  def test_comment_fix_changes_one_line
    out = RetrodexQuietEvents.fix(COMMENT_SOURCE)
    assert out && out != COMMENT_SOURCE
    assert_equal COMMENT_SOURCE.lines.size, out.lines.size
    diff = COMMENT_SOURCE.lines.zip(out.lines).reject { |a, b| a == b }
    assert_equal 1, diff.size
    assert_nil RetrodexQuietEvents.fix(out)
    assert_nil RetrodexQuietEvents.fix("def pbEventCommentInput(*args)\n  list = args[0].list\nend\n")
    assert_nil RetrodexQuietEvents.fix(nil)
    assert RetrodexQuietEvents.fix(COMMENT_SOURCE.gsub("\n", "\r\n"))
  end

  def test_comment_answers_unchanged
    list = [Command.new(101, ["hi"]), Command.new(108, ["Trainer(4)"]), Command.new(408, ["first"]),
      Command.new(408, ["second"]), Command.new(108, ["NoShadow"]), Command.new(0, [])]
    pages = [Page.new(list), Page.new([]), Page.new(nil), Page.new(Command.new(108, ["NoShadow"])), Page.new("text")]
    old, new = comments(false), comments(true)
    pages.each do |page|
      [["Trainer(4)", 0], ["Trainer(4)", 1], ["Trainer(4)", 2], ["Trainer(4)", 9], ["NoShadow", 0], ["NoShadow", 1], ["Nothing", 2]].each do |trigger, n|
        a = (old.pbEventCommentInput(page, n, trigger) rescue $!.class)
        b = (new.pbEventCommentInput(page, n, trigger) rescue $!.class)
        assert_equal [a], [b], "#{page.list.inspect} #{trigger} #{n}" # nil is a valid answer
      end
    end
    assert_equal NoMethodError, (new.pbEventCommentInput(nil, 0, "NoShadow") rescue $!.class)
    assert_equal NoMethodError, (old.pbEventCommentInput(nil, 0, "NoShadow") rescue $!.class)
  end

  # A command that adds one more to the list while it is read: the loop sees it
  # only when it reads the list itself, not a copy.
  def commands_read(fixed)
    list, count = [], 0
    command = lambda do
      Command.new(108, [""]).tap do |c|
        c.define_singleton_method(:code) { count += 1; list << command.() if list.size == 1; 108 }
      end
    end
    list << command.()
    comments(fixed).pbEventCommentInput(Page.new(list), 0, "NoShadow")
    count
  end

  def test_comment_list_not_copied
    assert_equal 1, commands_read(false)
    assert_equal 2, commands_read(true)
  end
end

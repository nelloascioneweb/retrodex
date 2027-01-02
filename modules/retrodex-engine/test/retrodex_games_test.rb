# Tests for the per-game changes in the engine preload
# (modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb,
# sections retrodex-controls, retrodex-source, retrodex-snapshot, retrodex-reborn,
# retrodex-fireash, retrodex-ut, retrodex-xeno, retrodex-silent-midi, retrodex-pokez,
# retrodex-desolation, retrodex-rejuv, retrodex-gsvitro, retrodex-tgom, retrodex-reunion, retrodex-insurgence, retrodex-delta). The script lines below are the few lines
# of each game that the preload expects, as they are in Reborn 19.5.0, Fire Ash 3.7.1,
# Pokemon Z 2.13, Pokemon Desolation 6.0.0, Pokemon GS Vitro 2.0.3 and
# Pokemon This Gym of Mine 4.2.3.
# Run: ruby modules/retrodex-engine/test/retrodex_games_test.rb
require "minitest/autorun"
require "minitest/mock"
require "tmpdir"
require "fileutils"
require "zlib"
require "stringio"

module System
  LOG = []
  def self.puts(s) LOG << s.to_s end
end
class Color
  attr_reader :red, :green, :blue, :alpha
  def initialize(r, g, b, a = 255) @red, @green, @blue, @alpha = r, g, b, a end
end
module Input
  A = 11; B = 12; C = 13; X = 14; Y = 15; Z = 16; L = 17; R = 18; ALT = 23; D = 31; E = 32; CTRL = 33
  def self.text_input; false; end
  @down = []
  @fresh = []
  # Each confirm_text? call is one frame: a key triggers on the first frame
  # it is down.
  def self.down=(keys) @fresh = keys - @down; @down = keys end
  @held_since_before = false
  def self.held_since_before=(v) @held_since_before = v end
  def self.trigger?(b)
    hit = @fresh.include?(b) && !@held_since_before
    @fresh = []
    hit
  end
  def self.press?(b) @down.include?(b) end
  def self.repeat?(b) @down.include?(b) end
  def self.release?(b) false end
  def self.time?(b) @down.include?(b) ? 1.0 : 0 end
end
class Bitmap
  def initialize(*a) @args = a end
  attr_reader :args
end
module Graphics
  def self.snap_to_bitmap; :engine; end
end
module RPG
  class EventCommand
    attr_accessor :code, :indent, :parameters
    def initialize(code, indent, parameters) @code, @indent, @parameters = code, indent, parameters end
  end
end

# The engine's load_data opens names exactly (no path cache); the preload's
# retrodex-path section finds the real name ignoring case.
module Kernel
  LOADED = {"Data/Tilesets.rxdata" => :tilesets}
  def load_data(file, *rest)
    LOADED.fetch(file) { raise Errno::ENOENT, file }
  end
end
module RetrodexPath
  def self.real(p) Kernel::LOADED.keys.find { |k| k.downcase == p.downcase } || p end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
SRC = File.read(PRELOAD)
eval(SRC[/^module RetrodexPad\n.*?^end\n/m] || raise("RetrodexPad not found"), TOPLEVEL_BINDING, PRELOAD)
eval(SRC[/^module RetrodexRuby18\n.*?^end\n/m] || raise("RetrodexRuby18 not found"), TOPLEVEL_BINDING, PRELOAD)
eval(SRC[/^module RetrodexOpalo\n.*?^end\n/m] || raise("RetrodexOpalo not found"), TOPLEVEL_BINDING, PRELOAD)
%w[retrodex-exit retrodex-hidden-scripts retrodex-script-names retrodex-controls retrodex-source retrodex-snapshot retrodex-reborn retrodex-fireash retrodex-ut retrodex-xeno retrodex-silent-midi retrodex-pokez retrodex-desolation retrodex-rejuv retrodex-gsvitro retrodex-tgom retrodex-reunion retrodex-uranium retrodex-anil retrodex-insurgence retrodex-solar retrodex-africanvs retrodex-gadir retrodex-copper retrodex-void retrodex-sevii retrodex-perseida retrodex-orre retrodex-reminiscencia retrodex-infinitefusion retrodex-flameice retrodex-solareclipse retrodex-oneshot retrodex-slot-keys retrodex-drawn-keys retrodex-delta retrodex-map-layer retrodex-darkness retrodex-bush retrodex-empty-tiles retrodex-autotile-strips retrodex-battle-pictures retrodex-outline retrodex-circle retrodex-saved-language retrodex-quiet-events retrodex-win32-kept retrodex-file-char retrodex-badge retrodex-old-names retrodex-essentials-fixes].each do |name|
  section = SRC[/^# >>> #{name}.*?^# <<< #{name}$/m] or raise "#{name} section not found"
  eval(section, TOPLEVEL_BINDING, PRELOAD)
end

class RetrodexGamesTest < Minitest::Test
  REBORN_SCENE_MAP = <<~'RUBY'
    class Scene_Map
      def update
        # Pause Menu
        if Input.trigger?(Input::B)
          unless pbMapInterpreterRunning? || $game_system.menu_disabled || $game_player.moving?
            $game_temp.menu_calling = true
          end
        end

        # Autorun / Smart Travel
        if Input.time?(Input::A) >= 0.5
          unless pbMapInterpreterRunning?
            smartTravel()
          end
        elsif Input.release?(Input::A) && !Input.press?(Input::A)
          unless pbMapInterpreterRunning?
            $Settings.autorunning = 1
          end
        end

        # Coordinates / Quicksave
        if Input.time?(Input::Z) >= 0.5
          coordinates
        elsif Input.release?(Input::Z) && !Input.press?(Input::Z)
          quicksave
        end

        # Ready menu
        if Input.trigger?(Input::Y)
          ready
        end
      end
    end
  RUBY

  # A translation wraps the game's lookup after ours: once each, never for ever.
  def test_key_texts_wrapped_again
    mt = Module.new do
      def self.getFromHash(_type, key) "game #{key}" end
      def self.getFromMapHash(_type, key) "map #{key}" end
    end
    RetrodexKeyTexts.hook(mt)
    RetrodexKeyTexts.hook(mt)
    mt.singleton_class.class_eval do
      alias_method :getFromHash_before, :getFromHash
      def getFromHash(type, key) "patch #{getFromHash_before(type, key)}" end
    end
    2.times { assert_equal "patch game word", mt.getFromHash(0, "word") }
    assert_equal "map word", mt.getFromMapHash(0, "word")
  end

  def test_reborn_scene_map
    out = RetrodexSource.apply(REBORN_SCENE_MAP, RetrodexReborn::SCENE_MAP, "test")
    refute_nil out
    assert_includes out, "# Pause Menu\n    if Input.trigger?(Input::A)"
    assert_includes out, "elsif Input.trigger?(Input::L)\n      quicksave"
    assert_includes out, "# Ready menu\n    if Input.trigger?(Input::R)"
    refute_includes out, "Input.time?(Input::A)"
    refute_includes out, "Input.time?(Input::Z)"
  end

  def test_missing_text_leaves_script_as_it_is
    assert_nil RetrodexSource.apply("class Scene_Map; end\n", RetrodexReborn::SCENE_MAP, "test")
    assert System::LOG.any? { |l| l.include?("left as it is") }
  end

  def test_crlf_scripts
    src = "    # def_press?() bypasses swapped back/action inputs\r\n    input = ($PokemonSystem.runstyle == 1) ^ Input.def_press?(Input::ACTION)\r\n"
    out = RetrodexSource.apply(src, RetrodexFireAsh::PLAYER, "test")
    assert_equal src.sub("Input::ACTION", "Input::BACK"), out
  end

  def test_reborn_files_are_changed_when_read
    Dir.mktmpdir do |dir|
      Dir.mkdir(File.join(dir, "Scripts"))
      path = File.join(dir, "Scripts", "Walk_Run.rb")
      File.write(path, "    autorunning = $Settings.autorunning == 0 ? true : false\n\n    # Flip autorunning if Gamepad R2 button is pressed.\n    if !$joiplay && (Input::Controller.axes_trigger[1] >= 0.1 || Input.press?(Input::D))\n      autorunning = !autorunning\n    end\n")
      RetrodexSource.patch_file("Walk_Run.rb", "test run", RetrodexReborn::WALK_RUN)
      assert_includes File.read(path), "Input.press?(Input::B))"
      assert_includes File.read(path), "    autorunning = false\n"
      assert_includes File.open(path) { |f| f.read }, "Input.press?(Input::B))"
      other = File.join(dir, "Walk_Run.rb")
      File.write(other, "Input::D")
      assert_equal "Input::D", File.read(other)
    end
  end

  def test_reborn_controls_page_is_appended
    Dir.mktmpdir do |dir|
      Dir.mkdir(File.join(dir, "Scripts"))
      path = File.join(dir, "Scripts", "Controls.rb")
      File.write(path, "def controlsDialogue\nend\n")
      RetrodexSource.patch_file("Controls.rb", "test controls", [], RetrodexReborn::CONTROLS)
      text = File.read(path)
      assert_includes text, "class RetrodexRebornControlsScene"
      eval("def pbFadeOutIn(*); end", TOPLEVEL_BINDING)
      # The appended code must at least compile.
      RubyVM::InstructionSequence.compile(text)
    end
  end

  # Reborn/Desolation PC Item Storage: the hook goes on the class when it is
  # defined (TracePoint :end), once, with no loop.
  def test_item_storage_hook_on_class_end
    RetrodexItemPairs.watch
    eval("class ItemStorageScene; def pbChooseItem; [:POTION, 1]; end; end", TOPLEVEL_BINDING)
    assert_equal :POTION, ::ItemStorageScene.new.pbChooseItem
    eval("class ItemStorageScene; def pbChooseItem; [:REPEL, 2]; end; end", TOPLEVEL_BINDING)
    assert_equal :REPEL, ::ItemStorageScene.new.pbChooseItem
  ensure
    Object.send(:remove_const, :ItemStorageScene) rescue nil
  end

  def test_reborn_text_entry
    src = "      elsif (Input.triggerex?(Input::KEY_RETURN) || ($joiplay && Input.trigger?(Input::C))) && @sprites[\"entry\"].text.length >= @minlength\n"
    out = RetrodexSource.apply(src, RetrodexReborn::TEXT_ENTRY, "test")
    assert_includes out, "RetrodexReborn.confirm_text?"
  end

  # Reborn 19.5.0 TextEntry.rb:845 and :850 (the \n is two characters there).
  def test_reborn_text_help
    src = <<~'SRC'
      _INTL("Enter text using the keyboard.  Press\nESC to cancel, or ENTER to confirm."),
      _INTL("Enter text using the keyboard.\nPress ENTER to confirm."),
    SRC
    out = RetrodexSource.apply(src, RetrodexReborn::TEXT_HELP, "test")
    refute_nil out
    assert_includes out, 'keyboard.\nEnter (or A) confirms, B cancels.'
    assert_includes out, 'keyboard.\nEnter (or A) confirms.'
    refute_includes out, "ENTER"
  end

  # Reborn 19.5.0 TextEntry.rb:771-778 (Kernel.pbFreeText).
  def test_reborn_free_text
    src = <<~'SRC'
      if Input.triggerex?(Input::KEY_ESCAPE) || ($joiplay && Input.trigger?(Input::B))
        ret = currenttext
      end
      if Input.triggerex?(Input::KEY_RETURN) || ($joiplay && Input.trigger?(Input::C))
        ret = window.text
      end
      elsif (Input.triggerex?(Input::KEY_RETURN) || ($joiplay && Input.trigger?(Input::C))) && @sprites["entry"].text.length >= @minlength
    SRC
    out = RetrodexSource.apply(src, RetrodexReborn::FREE_TEXT, "test")
    assert_includes out, "|| RetrodexControls.cancel_text?\n  ret = currenttext"
    assert_includes out, "|| RetrodexReborn.confirm_text?\n  ret = window.text"
    assert_includes out, "($joiplay && Input.trigger?(Input::C))) && @sprites"
  end

  # A letter typed on the phone keyboard presses C for one frame only.
  def test_reborn_confirm_needs_a_held_for_two_frames
    Input.down = [Input::C]
    refute RetrodexReborn.confirm_text?
    Input.down = []
    refute RetrodexReborn.confirm_text?
    Input.down = [Input::C]
    refute RetrodexReborn.confirm_text?
    assert RetrodexReborn.confirm_text?
    refute RetrodexReborn.confirm_text?, "once per press"
  ensure
    Input.down = []
    RetrodexReborn.confirm_text?
  end

  # A held since before the name screen opened does not confirm.
  def test_confirm_needs_a_new_press
    Input.down = [Input::C]
    Input.held_since_before = true
    5.times { refute RetrodexControls.confirm_text? }
  ensure
    Input.held_since_before = false
    Input.down = []
    RetrodexReborn.confirm_text?
  end

  def test_reborn_buttons
    mod = Module.new do
      def self.trigger?(b) [Input::Z].include?(b) end
      def self.time?(b) b == Input::Z ? 2.0 : 0 end
    end
    mod.singleton_class.prepend(RetrodexReborn::Buttons)
    assert mod.trigger?(Input::E), "phone Y is turbo"
    refute mod.trigger?(Input::Z), "phone Y no longer quick saves"
    assert_equal 0, mod.time?(Input::Z)
  end

  def cmd(code, indent, params) RPG::EventCommand.new(code, indent, params) end

  def test_reborn_opening_choice
    list = [
      cmd(118, 0, ["Controls"]),
      cmd(111, 0, [12, "!$joiplay"]),
      cmd(101, 1, ["Do you wish to view any information about the "]),
      cmd(401, 1, ["game?"]),
      cmd(102, 1, [["Keyboard Controls", "Gamepad Controls", "Discord Activity", "Continue"], 4]),
      cmd(402, 1, [0, "Keyboard Controls"]),
      cmd(355, 2, ["s = DefaultKeyboardControlsScene.new"]),
      cmd(655, 2, ["pbFadeOutIn(99999) { s.pbRender }"]),
      cmd(119, 2, ["Controls"]),
      cmd(0, 2, []),
      cmd(402, 1, [1, "Gamepad Controls"]),
      cmd(355, 2, ["s = DefaultGamepadControlsScene.new"]),
      cmd(119, 2, ["Controls"]),
      cmd(0, 2, []),
      cmd(402, 1, [2, "Discord Activity"]),
      cmd(101, 2, ["Reborn has Discord integration"]),
      cmd(119, 2, ["Controls"]),
      cmd(0, 2, []),
      cmd(402, 1, [3, "Continue"]),
      cmd(0, 2, []),
      cmd(404, 1, []),
      cmd(101, 1, ["Controls can be reconfigured from the menu or by "]),
      cmd(401, 1, ["pressing F1."]),
      cmd(0, 1, []),
      cmd(411, 0, []),
    ]
    page = Struct.new(:list).new(list)
    map = Struct.new(:events).new({ 1 => Struct.new(:pages).new([page]) })
    $RETRODEX_LANG = "it"
    assert RetrodexReborn.fix_intro(map)
    choice = list.find { |c| c.code == 102 }
    assert_equal [["Comandi telefono", "Continue"], 2], choice.parameters
    assert_equal [[0, "Keyboard Controls"], [1, "Continue"]], list.select { |c| c.code == 402 }.map(&:parameters)
    refute list.any? { |c| c.parameters.to_s.include?("Gamepad") || c.parameters.to_s.include?("Discord") }
    assert_includes list.map(&:parameters).flatten.join, "alla voce Controls."
    refute RetrodexReborn.fix_intro(map), "second time: nothing left to change"
  ensure
    $RETRODEX_LANG = nil
  end

  def test_fire_ash_input_swap
    src = "      if $PokemonSystem && $PokemonSystem.swap_back_action == 1\r\n        if key == ACTION\r\n          key = BACK\r\n        end\r\n      end\r\n      \r\n      return key\r\n    end\r\n"
    out = RetrodexSource.apply(src, RetrodexFireAsh::INPUT, "test")
    assert_includes out, "key = RetrodexFireAsh.swap(key)\r\n      return key"
    assert_equal Input::R, RetrodexFireAsh.swap(Input::Z)
    assert_equal Input::Z, RetrodexFireAsh.swap(Input::R)
    assert_equal Input::C, RetrodexFireAsh.swap(Input::C)
  end

  def test_fire_ash_scripts
    $RGSS_SCRIPTS = [
      [1, "Scene_Map", "", "      elsif Input.def_trigger?(Input::BACK) # bypass swapped back/action inputs\r\n"],
      [2, "UI_Controls", "", "class ButtonEventScene < EventScene\r\nend\r\n"],
    ]
    assert RetrodexSource.patch_script("Scene_Map", "test", RetrodexFireAsh::SCENE_MAP)
    assert_includes $RGSS_SCRIPTS[0][3], "Input.def_trigger?(Input::ACTION)"
    assert RetrodexSource.patch_script("UI_Controls", "test", replace: RetrodexFireAsh::CONTROLS)
    RubyVM::InstructionSequence.compile($RGSS_SCRIPTS[1][3])
    refute RetrodexSource.patch_script("Nope", "test", [])
  end

  def test_ut_scripts_in_subfolders
    Dir.mktmpdir do |dir|
      sub = File.join(dir, "Data", "Scripts", "004_Game classes")
      FileUtils.mkdir_p(sub)
      path = File.join(sub, "010_Game_Player_Visuals.rb")
      File.write(path, "    return false if pbTerrainTag.must_walk\r\n    run_key = Input::ACTION\r\n")
      RetrodexSource.patch_file("010_Game_Player_Visuals.rb", "test ut run", RetrodexUT::PLAYER)
      text = File.open(path, "r") { |file| file.read }
      assert_includes text, "run_key = Input::BACK\r\n"
      ctl = File.join(dir, "Data", "Scripts", "002_UI_Controls.rb")
      File.write(ctl, "class ButtonEventScene < EventScene\r\nend\r\n")
      RetrodexSource.patch_file("002_UI_Controls.rb", "test ut controls", :replace, RetrodexUT::CONTROLS)
      assert_includes File.read(ctl), "addImage(0, 0, \"Graphics/Pictures/Controls help/help_bg\")"
    end
  end

  def test_ut_plugins
    require "zlib"
    entry = <<~'RUBY'.gsub("\n", "\r\n")
      class PokemonEntryScene
        def pbStartScene
          if minlength==0
            @sprites["helpwindow"]=Window_UnformattedTextPokemon.newWithSize(
               _INTL("Enter text using the keyboard. Press\nEnter to confirm, or Esc to cancel."),
               32,Graphics.height-96,Graphics.width-64,96,@viewport
            )
          else
            @sprites["helpwindow"]=Window_UnformattedTextPokemon.newWithSize(
               _INTL("Enter text using the keyboard.\nPress Enter to confirm."),
               32,Graphics.height-96,Graphics.width-64,96,@viewport
            )
          end
          loop do
            if Input.triggerex?(:ESCAPE) && @minlength==0
              ret=""
              break
            elsif Input.triggerex?(:RETURN) && @sprites["entry"].text.length>=@minlength
              ret=@sprites["entry"].text
              break
            end
          end
        end
      end
    RUBY
    other = "puts 1\r\n"
    data = [["BW Text Entry", {}, [["Plugins/BW/BW_TextEntry.rb", Zlib::Deflate.deflate(entry)], ["Plugins/BW/x.rb", Zlib::Deflate.deflate(other)]]]]
    RetrodexSource.patch_plugins(data, [["test", RetrodexUT::TEXT_ENTRY], ["test menu", RetrodexUT::MENU]])
    out = Zlib::Inflate.inflate(data[0][2][0][1])
    assert_includes out, "RetrodexControls.pick(RetrodexUT::TYPE_HELP)[0]"
    assert_includes out, "|| RetrodexControls.confirm_text?)"
    assert_equal other, Zlib::Inflate.inflate(data[0][2][1][1])
    RubyVM::InstructionSequence.compile(out)
  end

  def test_ut_maps
    list = [cmd(111, 0, [0, 1002, 1]), cmd(111, 1, [11, 11]), cmd(111, 0, [11, 12]),
            cmd(101, 0, ["Tu estado cambiar\u00e1 temporalmente ... ('C' / 'Espacio' / 'A' en caso de Joyplay)."]),
            cmd(101, 0, ["Para activar el <b>turbo</b>, pulsa la tecla \"Q\"</b>. S\u00f3lo recomendado."])]
    page = Struct.new(:list).new(list)
    map = Struct.new(:events).new({ 2 => Struct.new(:pages).new([page]) })
    $RETRODEX_LANG = "it"
    RetrodexUT.fix_ditto(map)
    RetrodexUT.fix_turbo_text(map)
    assert_equal [11, 12], list[1].parameters
    assert_includes list[3].parameters[0], "tasto A"
    assert_includes list[4].parameters[0], "<b>Y</b>"
  ensure
    $RETRODEX_LANG = nil
  end

  # Every text table has the four app languages, with the same buttons in
  # the same order as the English one.
  def test_xenoverse_ruby3_scripts
    win = "if defined?($MKXP)\nelse\n  @@RGSSWINDOW=nil\n  def x\n    raise \"Can't find RGSS player window\"\n    return 0\n  end\nend\n"
    out = RetrodexSource.apply(win, RetrodexXeno::WIN32API, "test")
    assert_includes out, "else\nclass Win32API\n  @@RGSSWINDOW=nil\n"
    RubyVM::InstructionSequence.compile(out)
    online = "def m\nbegin\n          yield record\n        else\n          done\n        end\nend\n"
    out = RetrodexSource.apply(online, [RetrodexXeno::ONLINE[0]], "test")
    RubyVM::InstructionSequence.compile(out)
    assert_includes out, "rescue Exception\n          raise\n        else\n"
  end

  def test_xenoverse_controls
    map = "    if Input.trigger?(Input::B)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled or $game_player.moving? or $game_switches[802]\n    end\n" \
      "    if ($MKXP ? Input.triggerex?(:R) : Input.triggerex?(0x52)) && $game_switches[943] #reset\n" \
      "      if Input.trigger?(Input::R)\n        unless pbMapInterpreterRunning? or x\n" \
      "    if Input.trigger?(Input::F5)\n"
    out = RetrodexSource.apply(map, RetrodexXeno::SCENE_MAP, "test")
    assert_includes out, "if Input.trigger?(Input::A)\n      unless"
    assert_includes out, "Input.trigger?(Input::F5) || Input.trigger?(Input::L)"
    assert_includes out, "|| Input.trigger?(Input::R)) && $game_switches[943]"
    assert_includes out, "if Input.trigger?(Input::R) && !$game_switches[943]\n"
    run = RetrodexSource.apply("    return Input.press?(Input::A) &&\n", RetrodexXeno::RUN, "test")
    assert_equal "    return Input.press?(Input::B) &&\n", run
  end

  # The bush's depth is noted, so a character in it is not made again on every frame.
  Object.const_set(:Rect, Struct.new(:x, :y, :width, :height)) unless defined?(Rect)
  # A picture as rows of letters, enough for blt.
  class RowsBitmap
    attr_reader :rows, :width, :height, :copies
    def initialize(width, height) @width, @height, @copies = width.to_i, height, 0; @rows = Array.new(height) { ' ' * width } end
    def fill; @rows.each_with_index { |r, y| r.replace((0...@width).map { |x| (33 + (x * 7 + y * 13) % 90).chr }.join) }; self end
    def bitmap; self end
    def clone; b = RowsBitmap.new(@width, @height); b.rows.each_with_index { |r, y| r.replace(@rows[y]) }; b end
    def blt(x, y, from, rect)
      @copies += 1
      x = x.to_i
      rect.height.times do |i|
        next unless (0...@height).cover?(y + i) && (0...from.height).cover?(rect.y + i)
        rect.width.times { |k| @rows[y + i][x + k] = from.rows[rect.y + i][rect.x + k] if (0...@width).cover?(x + k) }
      end
    end
    def disposed?; @gone end
    def dispose; @gone = true end
  end

  SHADOW_GAME = <<~'RUBY'
    class LeanSprite
      attr_accessor :bitmap
      def skew(angle=90)
        return false if !self.bitmap
        angle=angle*(Math::PI/180)
        bitmap=self.bitmap
        rect=Rect.new(0,0,bitmap.width,bitmap.height)
        width=rect.width+((rect.height-1)/Math.tan(angle))
        self.bitmap=RetrodexGamesTest::RowsBitmap.new(width.to_i,rect.height)
        for i in 0...rect.height
          y=rect.height-i
          x=i/Math.tan(angle)
          self.bitmap.blt(x+rect.x,y+rect.y,bitmap,Rect.new(0,y,rect.width,1))
        end
      end
    end
    class LeanPokemon
      attr_accessor :shadow, :isSub, :made
      def initialize(bitmap, substitute)
        @bitmap, @substitute, @sprite, @shadow = bitmap, substitute, LeanSprite.new, LeanSprite.new
      end
      def update(angle=74)
        if @isSub
          @substitute.update
          @sprite.bitmap=@substitute.bitmap.clone
          @shadow.bitmap=@substitute.bitmap.clone
        else
          @bitmap.update do |bitmap,index,scale|
          end
          @sprite.bitmap=@bitmap.bitmap.clone
          @shadow.bitmap=@bitmap.bitmap.clone
        end
        @shadow.skew(angle)
      end
      def other; end
    end
  RUBY

  class LeanFrames
    attr_accessor :currentIndex, :bitmap
    def initialize; @currentIndex = 0; @bitmap = RowsBitmap.new(20, 60).fill end
    def update; end
  end

  def test_battle_shadow_same_picture_fewer_copies
    fixed = RetrodexEssentialsFixes.fix_script(SHADOW_GAME, "EliteBattle_Sprites")
    assert_equal SHADOW_GAME.count("\n"), fixed.count("\n")
    old, new = Module.new, Module.new
    old.module_eval(SHADOW_GAME)
    new.module_eval(fixed)
    [45, 60, 74, 80, 89].each do |angle|
      a, b = [old, new].map { |m| s = m::LeanSprite.new; s.bitmap = RowsBitmap.new(20, 60).fill; s.skew(angle); s.bitmap }
      assert_equal a.rows, b.rows, "angle #{angle}"
      assert_operator b.copies, :<=, a.copies
      assert_operator b.copies, :<, a.copies / 3 if angle == 74
    end
    assert_nil RetrodexEssentialsFixes.fix_script(fixed, "again")
    assert_equal RetrodexLeanShadow.fix(SHADOW_GAME), RetrodexLeanShadow.fix(SHADOW_GAME.gsub("\n", "\r\n")).delete("\r")
    # As Sevii Islands and Africanvs write the same loop.
    other = SHADOW_GAME.sub("x=i/Math.tan(angle)", "x = (angle == 90) ? 0 : i/Math.tan(angle)")
    refute_equal SHADOW_GAME, other
    theirs, ours = Module.new, Module.new
    theirs.module_eval(other)
    ours.module_eval(RetrodexEssentialsFixes.fix_script(other, "Sprites"))
    [45, 74, 89, 90].each do |angle|
      a, b = [theirs, ours].map { |m| s = m::LeanSprite.new; s.bitmap = RowsBitmap.new(20, 60).fill; s.skew(angle); s.bitmap }
      assert_equal a.rows, b.rows, "angle #{angle}"
      assert_operator b.copies, :<, a.copies / 3 if angle >= 74
    end
  end

  # Written for this test, as Elite Battle: DX's utilities sway a sprite.
  SWAY_GAME = <<~'RUBY'
    class SwaySprite
      attr_accessor :bitmap, :storedBitmap, :skew_d
      def memorize_bitmap; @storedBitmap = self.bitmap.clone end
      def skew(angle = 90)
        return false if !self.bitmap
        return false if angle == self.skew_d
        piangle = angle*(Math::PI/180)
        bmp = self.storedBitmap ? self.storedBitmap : self.bitmap
        width = bmp.width
        width += ((bmp.height - 1)/Math.tan(piangle)).abs if angle != 90
        self.bitmap = Bitmap.new(width, bmp.height)
        for i in 0...bmp.height
          y = bmp.height - i
          x = (angle == 90) ? 0 : i/Math.tan(piangle)
          self.bitmap.blt(x, y, bmp, Rect.new(0, y, bmp.width, 1))
        end
        @calMidX = (angle <= 90) ? bmp.width/2 : (self.bitmap.width - bitmap.width/2)
        self.skew_d = angle
      end
      def x_mid; @calMidX end
    end
  RUBY

  def sway_games
    fixed = RetrodexEssentialsFixes.fix_script(SWAY_GAME, "Utilities")
    assert_equal SWAY_GAME.count("\n"), fixed.count("\n")
    assert_nil RetrodexEssentialsFixes.fix_script(fixed, "again")
    [SWAY_GAME, fixed].map { |code| m = Module.new; m.const_set(:Bitmap, RowsBitmap); m.module_eval(code); m }
  end

  def test_battle_grass_sways_with_the_same_pictures
    old, new = sway_games
    a, b = [old, new].map { |m| s = m::SwaySprite.new; s.bitmap = RowsBitmap.new(20, 60).fill; s.memorize_bitmap; s }
    angles = [89.5, 89, 88, 86, 84, 82, 80, 81, 85, 90, 91, 92.5, 96, 100, 98, 90, 88, 80]
    copies = [0, 0]
    angles.each do |angle|
      [a, b].each_with_index { |s, i| s.skew(angle); copies[i] += s.bitmap.copies }
      assert_equal a.bitmap.rows, b.bitmap.rows, "angle #{angle}"
      assert_equal a.x_mid, b.x_mid
    end
    assert_operator copies[1], :<, copies[0] / 5
    # Not memorized: made from the picture it shows, never kept.
    c, d = [old, new].map { |m| s = m::SwaySprite.new; s.bitmap = RowsBitmap.new(20, 60).fill; s }
    [80, 100, 80].each { |angle| [c, d].each { |s| s.skew(angle) }; assert_equal c.bitmap.rows, d.bitmap.rows }
  end

  def test_battle_grass_kept_only_while_it_is_the_same
    _, new = sway_games
    s = new::SwaySprite.new
    s.bitmap = RowsBitmap.new(20, 60).fill
    s.memorize_bitmap
    s.skew(80); first = s.bitmap
    s.skew(84)
    s.skew(80)
    assert_same first, s.bitmap
    first.dispose
    s.skew(84); s.skew(80)
    refute_same first, s.bitmap
    refute s.bitmap.disposed?
    again = s.bitmap
    s.bitmap = RowsBitmap.new(20, 60); s.memorize_bitmap
    s.skew(84); s.skew(80)
    refute_same again, s.bitmap
    assert_equal [' ' * 20], s.bitmap.rows.map { |r| r[0, 20] }.uniq
    (1..60).each { |i| s.skew(100 + i) }
    assert_operator s.instance_variable_get(:@retrodex_sway)[1].size, :<=, RetrodexLeanShadow::SWAYS
    RetrodexLeanShadow.off = true
    s.skew(80); one = s.bitmap; s.skew(84); s.skew(80)
    refute_same one, s.bitmap
  ensure
    RetrodexLeanShadow.off = nil
  end

  # Uranium has lighter shadows of its own: the shared fix leaves them alone.
  def test_battle_shadow_of_uranium_left_alone
    RetrodexUranium::SHADOWS.each { |_, new| assert_nil RetrodexLeanShadow.fix("def update(angle=74)\n#{new}end\n") }
  end

  def test_battle_shadow_made_only_when_it_changes
    game = Module.new
    game.module_eval(RetrodexEssentialsFixes.fix_script(SHADOW_GAME, "EliteBattle_Sprites"))
    frames, doll = LeanFrames.new, LeanFrames.new
    pokemon = game::LeanPokemon.new(frames, doll)
    step = ->(angle = 74) { was = pokemon.shadow.bitmap; pokemon.update(angle); !was.equal?(pokemon.shadow.bitmap) }
    assert step.call
    refute step.call
    frames.currentIndex = 1
    assert step.call
    refute step.call
    assert step.call(76)
    pokemon.isSub = true
    assert step.call(76)
    refute step.call(76)
    pokemon.isSub = false
    assert step.call(76)
    assert_equal 1, (1..RetrodexLeanShadow::KEEP).count { step.call(76) }
    RetrodexLeanShadow.off = true
    assert step.call(76)
  ensure
    RetrodexLeanShadow.off = nil
  end

  def test_xeno_bush_picture_once
    src = "      @character_name = @character.character_name\n      @character_hue = @character.character_hue\n" \
          "      if @tile_id >= 384\n        @charbitmap.dispose if @charbitmap\n"
    out = RetrodexSource.apply(src, RetrodexXeno::BUSH, "test")
    assert_equal 1, out.scan("@oldbushdepth = @character.bush_depth\n").length
  end

  def test_xenoverse_command_screen
    src = "def a\n\t\ttextpos.push([_INTL(\"Move / Navigate\"),360,67,2,Color.new(248,248,248)])\n" \
      "\t\ttextpos.push([_INTL(\"Interact / Confirm\"),360,122,2,Color.new(248,248,248)])\n" \
      "\t\ttextpos.push([_INTL(\"Cancel / Close / Men\u00f9\"),360,174,2,Color.new(248,248,248)])\n" \
      "\t\ttextpos.push([_INTL(\"Hold to Run\"),360,225,2,Color.new(248,248,248)])\n" \
      "\t\ttextpos.push([_INTL(\"Registered Item\"),360,276,2,Color.new(248,248,248)])\nend\n" \
      "def b\n\t\t\ttextpos.push([_INTL(\"Open MN Function\"),360,84,2,Color.new(248,248,248)])\n" \
      "\t\t\ttextpos.push([_INTL(\"Open Achievement list\"),360,140,2,Color.new(248,248,248)])\n" \
      "\t\t\ttextpos.push([_INTL(\"Open Pok\u00e9dex\"),360,194,2,Color.new(248,248,248)])\n" \
      "\t\t\ttextpos.push([_INTL(\"Open Region Map\"),360,245,2,Color.new(248,248,248)])\nend\n"
    out = RetrodexSource.apply(src, RetrodexXeno::CMD_SCREEN, "test")
    refute_includes out, "_INTL"
    assert_equal 2, out.scan("RetrodexXeno.cmd_labels").length
    RubyVM::InstructionSequence.compile(out)
    RetrodexXeno::CMD_TEXTS.each_value do |pages|
      pages.each_with_index { |t, i| assert_equal RetrodexXeno::CMD_ROWS[i].length, t.length }
    end
    assert_match RetrodexXeno::CMD_PAGES[0], "Graphics/Pictures/NewCmd/page1"
    assert_match RetrodexXeno::CMD_PAGES[1], "Graphics\\Pictures\\NewCmd\\page2.png"
    refute_match RetrodexXeno::CMD_PAGES[0], "Graphics/Pictures/NewCmd/page2"
  end

  def test_xenoverse_final_credits_with_a_windows_1252_letter
    line = %(    @credits = File.open("PBS/credits.txt").read.split("\\n")\n)
    out = RetrodexSource.apply(line + line, RetrodexXeno::CREDITS, "test")
    assert_equal 2, out.scan("RetrodexXeno.credits_text").length
    text = "Staff\n\"Pok\xE9mon Essentials\" was created by:\nPoccil"
    assert_raises(ArgumentError) { text.split("\n") }
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p("#{dir}/PBS")
      File.binwrite("#{dir}/PBS/credits.txt", text)
      Dir.chdir(dir) { eval(out) }
    end
    assert_equal ["Staff", "\"Pok\u00e9mon Essentials\" was created by:", "Poccil"], @credits
    assert_equal "già", RetrodexXeno.credits_text("già")
  end

  # A picture that only remembers what is drawn on it.
  class KeyPicture
    Font = Struct.new(:name, :size, :bold, :color)
    attr_reader :width, :height, :rows, :drawn, :font
    def initialize(width, height) @width, @height, @rows, @drawn, @font = width, height, [], [], Font.new("Barlow", 22, true, :white) end
    def clear() @rows.clear end
    def fill_rect(x, y, w, h, color) @rows << [x, y, w, h, color] end
    def get_pixel(_x, y) Color.new(10, 20, 30, y.zero? ? 0 : 128) end
  end

  def with_drawn_buttons
    saved = %i[button pill].to_h { |m| [m, RetrodexControls.method(m)] }
    RetrodexControls.define_singleton_method(:button) { |b, x, y, label, size = 40, name = nil| b.drawn << [label, x, y, size, size] }
    RetrodexControls.define_singleton_method(:pill) { |b, x, y, w, h, label, name = nil| b.drawn << [label, x, y, w, h] }
    yield
  ensure
    saved.each { |m, body| RetrodexControls.define_singleton_method(m, body) }
  end

  def test_xenoverse_pictures_with_keys
    names = RetrodexXeno::KEY_PICTURES
    assert_match RetrodexXeno.key_picture("OptionsNew/lowerbar"), "Graphics/Pictures/OptionsNew/lowerbar"
    assert_match RetrodexXeno.key_picture("DexNew/Info_Shiny"), "Graphics\\Pictures\\DexNew\\info_shiny.png"
    refute_match RetrodexXeno.key_picture("trcardbar"), "Graphics/Pictures/trcardbarx"
    refute_match RetrodexXeno.key_picture("OptionsNew/lowerbar"), "Graphics/Pictures/StorageNew/lowerbar"
    with_drawn_buttons do
      names.each do |name, (width, height, *keys)|
        b = KeyPicture.new(width, height)
        RetrodexXeno.draw_keys(b, width, height, keys)
        assert_equal keys.map(&:last), b.drawn.map(&:first), name
        b.drawn.each do |label, x, y, w, h|
          assert x >= 0 && y >= 0 && x + w <= width && y + h <= height, "#{name}: #{label} out of the picture"
        end
        b.rows.each { |x, y, w, h, _| assert x >= 0 && y >= 0 && x + w <= width && y + h <= height, name }
        # A row of nothing would make the engine take the bar for empty.
        b.rows.each { |*, color| assert_operator color.alpha, :>=, 1, name }
        keys.each { |x, _, w, _, from, _| refute (x...x + w).cover?(from), "#{name}: background taken from the key" if from }
      end
      # Default, save, back in the options: SELECT, Y, B on the phone.
      b = KeyPicture.new(512, 32)
      _, _, *keys = names["OptionsNew/lowerbar"]
      RetrodexXeno.draw_keys(b, 512, 32, keys)
      assert_equal %w[SELECT Y B], b.drawn.map(&:first)
      # Another picture under that name stays as the game drew it.
      other = KeyPicture.new(640, 40)
      RetrodexXeno.draw_keys(other, 512, 32, keys)
      assert_empty other.rows + other.drawn
      # So do the keys of a PC with a keyboard, which are the right ones.
      begin
        $RETRODEX_DESKTOP = true
        b = KeyPicture.new(512, 32)
        RetrodexXeno.draw_keys(b, 512, 32, keys)
        assert_empty b.rows + b.drawn
      ensure
        $RETRODEX_DESKTOP = nil
      end
    end
  end

  # Report 271: the only one of the player is down, and has no partner.
  def test_xenoverse_foe_with_no_one_in_front
    line = "    opponent=opponent.pbPartner if opponent && opponent.isFainted?\r\n"
    score = "        basedamage=(basedamage*100.0/opponent.hp)\r\n"
    out, score = RetrodexSource.apply(line + score, RetrodexXeno::NO_PARTNER, "test").lines
    battler = Struct.new(:pokemon, :hp, :pbPartner) { def isFainted?; hp <= 0; end }
    pick = ->(opponent) { eval(out); opponent }
    down = battler.new(:down, 0, battler.new(nil, 0))
    assert_same down, pick.(down)
    other = battler.new(:other, 5)
    assert_same other, pick.(battler.new(:down, 0, other))
    assert_same other, pick.(other)
    assert_nil pick.(nil)
    share = ->(opponent, basedamage) { eval(score); basedamage }
    assert_equal 0, share.(down, 0)
    assert_equal 200, share.(other, 10)
  end

  def test_xenoverse_text_entry
    src = "    if Input.triggerex?(0x1B)\n      ret=currenttext\n    end\n    if Input.triggerex?(13)\n      ret=window.text\n    end\n" \
      "      if Input.triggerex?(0x1B) && @minlength==0\n      if Input.triggerex?(13) && @sprites[\"entry\"].text.length>=@minlength\n" \
      "  window.dispose\n  Input.update\n  return ret\nend\n" \
      "  def pbEndScene\n    pbFadeOutAndHide(@sprites)\n    pbDisposeSpriteHash(@sprites)\n    @viewport.dispose\n  end\n"
    out = RetrodexSource.apply(src, RetrodexXeno::TEXT_ENTRY, "test")
    assert_equal 2, out.scan("Input.text_input = false").length
    assert_equal 2, out.scan("RetrodexControls.confirm_text?").length
    assert_equal 2, out.scan("RetrodexControls.cancel_text?").length
    help = "textpos.push([_INTL(\"Enter text using the keyboard. Press ENTER to confirm.\"),256,2,2,c])\n" \
      "textpos.push([_INTL(\"Enter text using the keyboard. Press ESC to cancel, or ENTER to confirm.\"),256,2,2,c])\n"
    out = RetrodexSource.apply(help, RetrodexXeno::TEXT_HELP, "test")
    assert_includes out, "RetrodexControls.pick(RetrodexXeno::TYPE_HELP)[1],256"
    snap = "if $MKXP\n  module Graphics\n    def self.snap_to_bitmap\n      return Graphics.mkxp_snap_to_bitmap\n    end\n  end\nend\n"
    out = RetrodexSource.apply(snap, RetrodexXeno::COMP_SNAP, "test")
    refute_includes out, "mkxp_snap_to_bitmap"
    RubyVM::InstructionSequence.compile(out)
  end

  def test_xenoverse_phone_keys
    k = ->(t) { RetrodexXeno.phone_keys(t) }
    assert_equal "Qui c'\u00e8 scritto di tenere premuto il tasto B\nper correre pi\u00f9 veloce!",
      k.call("Qui c'\u00e8 scritto di premere il tasto Z\nper correre pi\u00f9 veloce!")
    assert_includes k.call("they say to hold Z-key to run faster"), "hold the B button to run"
    assert_includes k.call("[old]Puoi assegnare uno Strumento Base al tasto F5 per"), "al tasto L per"
    assert_includes k.call("[old]Per spostare gli strumenti nella Borsa, basta premere Z! Facile"), "basta premere X!"
    assert_includes k.call("bloccare il processo premendo X. Rimanendo"), "premendo B."
    assert_includes k.call("oppure usa il tasto A come scorciatoia!"), "tasto SELECT come"
    assert_equal "Premi X per il Retrodex", k.call("Premi Z per il Retrodex")
    assert_includes k.call("Just hit the <b>R-key</b> to call it!"), "the <b>R button</b>"
    # the menu is already on X, other texts and other types stay as they are
    menu = "segreto: Se premi il tasto X puoi aprire\nil men\u00f9 e salvare il gioco."
    assert_equal menu, k.call(menu)
    assert_equal "Premi.", k.call("Premi.")
    assert_nil k.call(nil)
    once = k.call("premendo X.")
    assert_equal once, k.call(once)
    msg = "def Kernel.pbMessageDisplay(msgwindow,message,letterbyletter=true,commandProc=nil)\r\n  return if !msgwindow\r\n  x=1\r\n"
    out = RetrodexSource.apply(msg, RetrodexXeno::MESSAGES, "test")
    assert_includes out, "  message=RetrodexXeno.phone_keys(message)\r\n"
    fb = "  def self.executeText(string)\n    x\n  end\n" \
      "def Kernel.pbMessageDisplayFullbox(msgwindow,message,letterbyletter=true,commandProc=nil)\n\treturn if !msgwindow\n"
    out = RetrodexSource.apply(fb, RetrodexXeno::FULLBOX, "test")
    assert_equal 2, out.scan("RetrodexXeno.phone_keys").length
    RubyVM::InstructionSequence.compile(out + "end\n")
  end

  def test_silent_midi
    hdr = "MThd".b + [6, 1, 2, 120].pack("NnnN")[0, 10]
    trk = ->(body) { "MTrk".b + [body.bytesize].pack("N") + body }
    # Xenoverse's blank.mid: title, time and key signature, tempo, end
    blank = hdr + trk.call(["00ff0308756e7469746c656400ff58040402180800ff59020000" \
      "00ff510309 27c000ff2f00".delete(" ")].pack("H*")) + trk.call(["00ff21010000ff2f00"].pack("H*"))
    assert RetrodexSilentMidi.no_length?(blank)
    # one note: running status, a delta that is not 0
    song = hdr + trk.call(["00903c40" "6000" "3c00" "00ff2f00"].pack("H*")) + trk.call(["00ff2f00"].pack("H*"))
    refute RetrodexSilentMidi.no_length?(song)
    refute RetrodexSilentMidi.no_length?("OggS")
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        FileUtils.mkdir_p("Audio/BGM")
        File.binwrite("Audio/BGM/blank.mid", blank)
        File.binwrite("Audio/BGM/song.mid", song)
        assert RetrodexSilentMidi.silent?("Audio/BGM/blank")
        refute RetrodexSilentMidi.silent?("Audio/BGM/song")
        refute RetrodexSilentMidi.silent?("Audio/BGM/missing")
      end
    end
  end

  # Pokemon Insurgence (report 78): the game aliases bgm_play and calls the
  # old one from its own; with prepend that never ended.
  def test_silent_midi_game_alias
    played = []
    audio = Module.new
    audio.define_singleton_method(:bgm_play) { |n, *a| played << n }
    audio.define_singleton_method(:bgm_stop) { played << :stop }
    audio.define_singleton_method(:bgs_play) { |n, *a| played << n }
    audio.define_singleton_method(:bgs_stop) { played << :bgs_stop }
    RetrodexSilentMidi.wrap(audio)
    RetrodexSilentMidi.wrap(audio) # a second load changes nothing
    audio.singleton_class.class_eval do
      alias_method :old_bgm_play, :bgm_play
      define_method(:bgm_play) { |n, *a| old_bgm_play(n, *a) }
    end
    RetrodexSilentMidi.stub(:silent?, ->(n) { n == "blank" }) do
      audio.bgm_play("song", 80)
      audio.bgm_play("blank")
      audio.bgs_play("rain")
    end
    assert_equal ["song", :stop, "rain"], played
  end

  # Released copies load their scripts from Data/Scripts.xvd (Marshal of
  # [id, title, zlib of the code in base64]): the same fixes, by title.
  def test_xenoverse_scripts_xvd
    require "zlib"
    win = "if !$MKXP\r\n  x\r\nelse\r\n  @@RGSSWINDOW=nil\r\n  def x\r\n    raise \"Can't find RGSS player window\"\r\n    return 0\r\n  end\r\nend\r\n"
    roam = "Events.onMapChange+=proc {|sender,e|\n   return if !$PokemonGlobal\n}\n"
    pack = ->(code) { Zlib::Deflate.deflate([code.b].pack("m")) }
    unpack = ->(e) { Zlib::Inflate.inflate(e[2]).unpack1("m") }
    RetrodexSource.patch_file("004_Win32API.rb", "test xvd", RetrodexXeno::WIN32API)
    Marshal.singleton_class.prepend(RetrodexXeno::XvdLoad)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "Scripts.xvd")
      File.binwrite(path, Marshal.dump([[1, "Win32API", pack.call(win)], [2, "PField_RoamingPokemon", pack.call(roam)], [3, "Other", pack.call("x = 1\n")]]))
      data = File.open(path, "rb") { |f| Marshal.load(f) }
      assert_includes unpack.call(data[0]), "else\r\nclass Win32API\r\n  @@RGSSWINDOW=nil"
      RubyVM::InstructionSequence.compile(unpack.call(data[0]))
      assert_includes unpack.call(data[1]), "lambda"
      assert_equal "x = 1\n", unpack.call(data[2])
      # other files are loaded as before
      other = File.join(dir, "Other.rxdata")
      File.binwrite(other, Marshal.dump([[1, "Win32API", pack.call(win)]]))
      assert_equal win, unpack.call(File.open(other, "rb") { |f| Marshal.load(f) }[0])
    end
    # Essentials' SpriteWindow aliases Marshal.load after the prepend: its
    # wrapper must still run once, without looping.
    calls = 0
    Marshal.singleton_class.class_eval do
      alias_method :rdx_test_oldload, :load
      define_method(:load) { |port, *arg| calls += 1; rdx_test_oldload(port, *arg) }
    end
    begin
      assert_equal [1, 2], Marshal.load(Marshal.dump([1, 2]))
      assert_equal 1, calls
    ensure
      Marshal.singleton_class.class_eval do
        alias_method :load, :rdx_test_oldload
        remove_method :rdx_test_oldload
      end
    end
    assert_equal "pokwes", RetrodexXeno.script_key("Pok\u00c3\u00a9WES")
    assert_equal RetrodexXeno.script_key("198_Pok\u00e9WES.rb"), RetrodexXeno.script_key("Pok\u00c3\u00a9WES")
    main = "    script = Zlib::Inflate.inflate(script)#.delete(\"\\r\")\r\n    script = script.unpack(\"m\").first\r\n"
    out = RetrodexSource.apply(main, RetrodexXeno::XVD_MAIN, "test")
    assert_includes out, "RetrodexXeno.xvd_text(script.unpack(\"m\").first)\r\n"
    assert_equal Encoding::UTF_8, RetrodexXeno.xvd_text("\u00e9".b).encoding
    assert_equal Encoding::BINARY, RetrodexXeno.xvd_text("\xff".b).encoding
  end

  def test_xenoverse_procs_with_return
    src = "Events.onMapChange+=proc {|sender,e|\n   return if !$PokemonGlobal\n   roam\n}\nkeep = proc { |a| a + 1 }\n"
    out = RetrodexXeno.fix_procs("Data/Scripts/089_PField_RoamingPokemon.rb", src)
    assert_includes out, "+=lambda {|sender=nil,e=nil,*|"
    assert_includes out, "keep = proc { |a| a + 1 }"
    assert_equal src, RetrodexXeno.fix_procs("Data/Other/089.rb", src)
    # a lambda returns from itself, whatever the arguments
    eval(out.sub("Events.onMapChange+=", "$xeno_h = ").sub("roam", "nil"))
    assert_nil $xeno_h.call(nil, [1])
    assert_nil $xeno_h.call
  end

  def test_every_language_has_every_text
    langs = RetrodexControls::TEXTS.keys
    assert_equal %w[it en es fr], langs
    # Opalo's module needs the whole game; only its texts are read here.
    opalo = eval(SRC[/^module RetrodexOpalo\n.*?^\tROWS = (\{.*?^\t\})/m, 1] || raise("Opalo ROWS not found"))
    tables = [opalo, RetrodexReborn::ROWS, RetrodexFireAsh::ROWS, RetrodexUT::ROWS,
              RetrodexPokeZ::ROWS, RetrodexDesolation::ROWS, RetrodexGSVitro::ROWS,
              RetrodexTGOM::ROWS, RetrodexTGOMRankUp::ROWS]
    tables.each do |rows|
      assert_equal langs, rows.keys
      rows.each_value { |list| assert_equal rows["en"].map(&:first), list.map(&:first) }
    end
    [RetrodexReborn::CHOICE, RetrodexReborn::AFTER, RetrodexUT::TYPE_HELP,
     RetrodexUT::TURBO_TEXT, RetrodexUT::SHOOT_TEXT, RetrodexXeno::TYPE_HELP,
     RetrodexControls::PRESS, RetrodexControls::PC_PRESS, RetrodexPokeZ::AFTER_PAGE,
     RetrodexTGOM::EMPTY_READY, RetrodexTGOMRankUp::EMPTY_READY].each { |t| assert_equal langs, t.keys }
  end

  # Opalo "Map - Klein": a screen capture made of Windows calls gave an empty
  # image to every effect that starts from a picture of the screen.
  def test_windows_screen_capture_becomes_the_engines
    klein = <<~'RUBY'
      module SnapTest
        def self.width; 512; end
        def self.height; 384; end
        BitBlt = nil
          def self.snap_to_bitmap
            bitmap = [width, height]
            BitBlt.call(bitmap)
            bitmap
        end
      end
    RUBY
    out = RetrodexSnapshot.fix(klein)
    eval(out, TOPLEVEL_BINDING)
    RetrodexSnapshot.stub(:capture, ->(w, h) { [:engine, w, h] }) do
      assert_equal [:engine, 512, 384], SnapTest.snap_to_bitmap
    end
    # GS Vitro, Xenoverse, Opalo: an empty capture when no resize script is found.
    assert_equal "    def self.snap_to_bitmap; RetrodexSnapshot.capture(width, height); end\n",
                 RetrodexSnapshot.fix("    def self.snap_to_bitmap; return nil; end\n")
    assert_nil RetrodexSnapshot.fix("bmp = Graphics.snap_to_bitmap")
  end

  # The engine evaluates the preload without an encoding comment: keep it
  # ASCII (non-ASCII text is written with \u escapes).
  def test_preload_is_ascii
    assert SRC.b.ascii_only?, "win32_wrap.rb must stay ASCII"
  end

  def test_pages_follow_the_app_language
    $RETRODEX_LANG = "it"
    assert_equal "Velocit\u00e0 del gioco (1x, 2x, 3x)", RetrodexControls.pick(RetrodexFireAsh::ROWS)[4][1]
    $RETRODEX_LANG = "es"
    assert_equal "Velocidad del juego (1x, 2x, 3x)", RetrodexControls.pick(RetrodexFireAsh::ROWS)[4][1]
    $RETRODEX_LANG = "fr"
    assert_equal "Vitesse du jeu (1x, 2x, 3x)", RetrodexControls.pick(RetrodexFireAsh::ROWS)[4][1]
    assert_equal "COMMANDES", RetrodexControls.texts[:title]
    $RETRODEX_LANG = "de"
    assert_equal "Game speed (1x, 2x, 3x)", RetrodexControls.pick(RetrodexFireAsh::ROWS)[4][1]
    $RETRODEX_LANG = nil
    assert_equal "CONTROLS", RetrodexControls.texts[:title]
  ensure
    $RETRODEX_LANG = nil
  end

  # The Windows app: a PC without a controller shows its keys, never the
  # phone buttons they stand for.
  def test_a_pc_shows_its_keys
    assert_equal "PRESS A", RetrodexControls.press
    assert_includes RetrodexControls.pick(RetrodexUT::TURBO_TEXT), "<b>Y</b>"
    RetrodexControls.stub(:keyboard?, true) do
      assert_equal "PRESS ENTER", RetrodexControls.press
      assert_includes RetrodexControls.pick(RetrodexUT::TURBO_TEXT), "<b>D</b>"
      assert_includes RetrodexControls.pick(RetrodexTGOM::EMPTY_READY), "registered to A for"
      assert_equal "hold the X button to run", RetrodexXeno.phone_keys("hold Z-key to run")
      assert_equal "press the Q button", RetrodexGSVitro.fix_text("press the Q key")
      assert_equal "Interact and confirm", "Interact and confirm (typed text too)".sub(RetrodexControls::PHONE_ONLY, "")
    end
  end

  # The same PC with a controller: the phone's buttons, from the moment it is
  # connected until it goes away.
  def test_a_controller_brings_back_the_phones_buttons
    text = "Enter text using the keyboard. Press ENTER to confirm."
    $RETRODEX_DESKTOP = true
    RetrodexPad.stub(:connected?, true) do
      refute RetrodexControls.keyboard?
      assert_equal "PRESS A", RetrodexControls.press
      assert_equal "A", RetrodexControls.keys_or("A", "Enter")
      assert_includes RetrodexKeyTexts.fix(text), "Press A to confirm"
      RetrodexPad.stub(:trigger?, ->(b) { b == :A }) do
        assert RetrodexControls.confirm_text?
        refute RetrodexControls.cancel_text?
      end
    end
    RetrodexPad.stub(:connected?, false) do
      assert RetrodexControls.keyboard?
      assert_equal text, RetrodexKeyTexts.fix(text)
      assert_equal "Enter", RetrodexControls.keys_or("A", "Enter")
      refute RetrodexControls.confirm_text?
    end
  ensure
    $RETRODEX_DESKTOP = nil
  end

  # Pokemon Z 2.13 (Data/Scripts.rxdata, scripts by name).
  def test_pokez_scene_map_and_run
    map = "    if Input.trigger?(Input::B)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled or $game_player.moving?\n        $game_temp.menu_calling = true\n        $game_temp.menu_beep = true\n      end\n    end\n" \
          "    if Input.trigger?(Input::A)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem && $PokemonSystem.runstyle==1\n        $PokemonGlobal.runtoggle=!$PokemonGlobal.runtoggle\n      end\n    end\n"
    out = RetrodexSource.apply(map, RetrodexPokeZ::SCENE_MAP, "test")
    assert_includes out, "    if Input.trigger?(Input::A)\n      unless pbMapInterpreterRunning?"
    assert_includes out, "    if Input.trigger?(Input::B)\n      if !pbMapInterpreterRunning?"
    run = "    input=($PokemonSystem.runstyle==1) ? ($PokemonGlobal && $PokemonGlobal.runtoggle) : Input.press?(Input::C)\n"
    assert_equal run.sub("Input::C", "Input::B"), RetrodexSource.apply(run, RetrodexPokeZ::WALK_RUN, "test")
    turbo = "    if $CanToggle && trigger?(Input::L) || trigger?(Input::ALT)\n"
    assert_includes RetrodexSource.apply(turbo, RetrodexPokeZ::TURBO, "test"), "RetrodexPokeZ.speed_key?"
  end

  def test_pokez_menu_texts
    menu = "      break if Input.trigger?(Input::B) || @done\r\n" \
           "    [\"[A] Heal\", 1],\r\n    [\"[S] Travel\", 2],\r\n    [\"[D] Compass\", 3],\r\n    [\"F1: Change Controls\", 4],\r\n"
    out = RetrodexSource.apply(menu, RetrodexPokeZ::MENU, "test")
    refute_nil out
    %w[SELECT R L].each { |k| assert_includes out, "[\#{RetrodexControls.label('#{k}')}]" }
    refute_includes out, "F1"
    assert_includes out, "Input.trigger?(Input::A) || @done"
    item = 'Kernel.pbMessage("Recuerda que puedes cambiar los controles pulsando F1.")'
    assert_includes RetrodexSource.apply(item, RetrodexPokeZ::CONTROLS_ITEM, "test"), "RetrodexPokeZ::AFTER_PAGE"
    tip = "To Mega Evolve, press Z (or the key you have assigned to the Z key) when choosing a move."
    RetrodexPokeZ::TEXTS.each { |re, to| tip = tip.gsub(re, RetrodexControls.keys(to)) }
    assert_equal "To Mega Evolve, press X when choosing a move.", tip
    assert_match RetrodexPokeZ::HELP_PICTURE, "Graphics/Pictures/helpbg"
    refute_match RetrodexPokeZ::HELP_PICTURE, "Graphics/Pictures/helpbg2"
  end

  def test_pokez_buttons
    mod = Module.new do
      def self.trigger?(b) [Input::L, Input::R].include?(b) end
      def self.press?(b) false end
      def self.repeat?(b) false end
      def self.release?(b) false end
    end
    mod.singleton_class.prepend(RetrodexPokeZ::Buttons)
    assert mod.trigger?(Input::Z), "the game's Z (compass, search) is on L"
    assert mod.trigger?(Input::Y), "the game's Y (travel, sort) is on R"
    refute mod.trigger?(Input::A)
  end

  # Pokemon Desolation 6.0.0 (Scripts/*.rb, read by its own loader).
  def test_desolation_walk_and_menu
    run = "    autorunning = $Settings.autorunning == 0 ? true : false\n    if (autorunning != Input.press?(Input::A)) \n"
    out = RetrodexSource.apply(run, RetrodexDesolation::WALK_RUN, "test")
    assert_equal "    autorunning = false\n    if (autorunning != Input.press?(Input::B)) \n", out
    map = "    # Pause Menu\n    if Input.trigger?(Input::B)\n      unless pbMapInterpreterRunning?\n"
    assert_includes RetrodexSource.apply(map, RetrodexDesolation::SCENE_MAP, "test"), "if Input.trigger?(Input::A)"
    sys = "    if triggerex?(:LALT) || (triggerex?(:M) && Input.text_input != true) || triggerex?(:RALT)\n      pbTurbo()\n"
    assert_includes RetrodexSource.apply(sys, RetrodexDesolation::TURBO, "test"), "if RetrodexDesolation.turbo_key? || triggerex?(:LALT)"
  end

  def test_desolation_text_entry
    src = "    if Input.triggerex?(0x1B)\n      ret=currenttext\n      break\n    end\n    if Input.triggerex?(13)\n      ret=window.text\n      break\n    end\n" \
          "      if Input.triggerex?(:ESCAPE) && @minlength==0\n        ret=\"\"\n        break\n      elsif Input.triggerex?(:RETURN) && @sprites[\"entry\"].text.length>=@minlength\n" \
          '         _INTL("Enter text using the keyboard.  Press\nESC to cancel, or ENTER to confirm."),' + "\n" \
          '         _INTL("Enter text using the keyboard.\nPress ENTER to confirm."),' + "\n"
    out = RetrodexSource.apply(src, RetrodexDesolation::TEXT_ENTRY, "test")
    refute_nil out
    out = RetrodexSource.apply(out, RetrodexDesolation::TEXT_HELP, "test")
    assert_equal 2, out.scan("RetrodexControls.cancel_text?").length
    assert_equal 2, out.scan("RetrodexControls.confirm_text?").length
    assert_includes out, 'Enter (or A) confirms, B cancels.'
    refute_includes out, "ENTER"
  end

  def test_desolation_menus_and_startup
    load = "      commands[cmdSaveDir=commands.length]=_INTL(\"Open Save Folder\")\n      commands[cmdControls=commands.length]=_INTL(\"Controls\")\n    else\n" \
           "      commands[cmdSaveDir=commands.length]=_INTL(\"Open Save Folder\")\n      commands[cmdControls=commands.length]=_INTL(\"Controls\")\n    end\n" \
           "      elsif cmdControls>=0 && command==cmdControls    \n        System.show_settings\n"
    out = RetrodexSource.apply(load, RetrodexDesolation::LOAD, "test")
    refute_includes out, "Open Save Folder"
    refute_includes out, "System.show_settings"
    assert_includes out, "RetrodexDesolation.show_controls"
    pause = "     elsif cmdControls>=0 && command==cmdControls\n       System.show_settings       \n"
    assert_includes RetrodexSource.apply(pause, RetrodexDesolation::PAUSE_MENU, "test"), "RetrodexDesolation.show_controls"
    main = "    rebornCheckRemoteVersion() if Reborn && $DEBUG != true\n    desolationCheckRemoteVersion() if Desolation && $DEBUG != true\n    puts (Time.now - $boottime)\n"
    refute_includes RetrodexSource.apply(main, RetrodexDesolation::MAIN, "test"), "desolationCheckRemoteVersion"
    nm = "end\n\nunless System.platform == \"Android\"\n  require 'socket'\nend\n\ndef desolationCheckRemoteVersion()\n"
    refute_includes RetrodexSource.apply(nm, RetrodexDesolation::NIGHTMARE, "test"), "socket"
    assert_match RetrodexDesolation::HELP_PICTURE, "Graphics/Pictures/helpbg2"
    refute_match RetrodexDesolation::HELP_PICTURE, "Graphics/Pictures/helpbg"
  end

  def test_desolation_buttons
    mod = Module.new do
      def self.trigger?(b) [Input::L, Input::R].include?(b) end
      def self.press?(b) false end
      def self.repeat?(b) false end
      def self.release?(b) false end
    end
    mod.singleton_class.prepend(RetrodexDesolation::Buttons)
    assert mod.trigger?(Input::Z), "quick save (Z) is on L"
    assert mod.trigger?(Input::Y), "registered items and tile puzzles (Y) are on R"
    assert mod.trigger?(Input::CTRL), "battle stat changes (Ctrl) are on L"
    refute mod.trigger?(Input::A)
  end


  # Desolation's Cache.rb loads "Data/tilesets.rxdata"; the file is Tilesets.rxdata.
  def test_load_data_ignores_case_like_windows
    assert_equal :tilesets, load_data("Data/tilesets.rxdata")
    assert_equal :tilesets, load_data("Data/Tilesets.rxdata")
    assert_raises(Errno::ENOENT) { load_data("Data/Nothing.rxdata") }
  end


  # The words after the key are in the language of the scripts: Spanish as the
  # game is made, or a translation's.
  def test_pokemon_z_keys_in_any_language
    [%w[Curar Viajar Br\u00fajula], %w[Cura Viaggia Bussola]].each do |heal, travel, compass|
      menu = "      break if Input.trigger?(Input::B) || @done\n" \
             "    [\"[A] #{heal}\", 1],\n    [\"[S] #{travel}\", 2],\n    [\"[D] #{compass}\", 3],\n    [\"F1: Cambia\", 4],\n"
      out = RetrodexSource.apply(menu, RetrodexPokeZ::MENU, "test")
      assert_includes out, "[\"[\#{RetrodexControls.label('SELECT')}] #{heal}\", 1]"
      assert_includes out, "[\"[\#{RetrodexControls.label('R')}] #{travel}\", 2]"
      assert_includes out, "[\"[\#{RetrodexControls.label('L')}] #{compass}\", 3]"
      assert_includes out, "[\"\", 4]"
    end
    item = "       Kernel.pbMessage(\"Puoi cambiare i comandi premendo F1.\")\n"
    assert_includes RetrodexSource.apply(item, RetrodexPokeZ::CONTROLS_ITEM, "test"), "RetrodexPokeZ::AFTER_PAGE"
    assert_nil RetrodexSource.apply("Kernel.pbMessage(\"altro\")", RetrodexPokeZ::CONTROLS_ITEM, "test")
    tip = "e premi Z (o il tasto che hai assegnato al tasto Z) durante"
    RetrodexPokeZ::TEXTS.each { |re, to| tip = tip.gsub(re, RetrodexControls.keys(to)) }
    assert_equal "e premi #{RetrodexControls.label('X')} durante", tip
  end

  def test_pokemon_z_bag_picture
    ["bag1", "bag8f", "bag3.png"].each { |f| assert_match RetrodexPokeZ::BAG_PICTURE, "Graphics/Pictures/#{f}" }
    %w[bag bagSel bagbg1 bag9 bag12].each { |f| refute_match RetrodexPokeZ::BAG_PICTURE, "Graphics/Pictures/#{f}" }
  end

  # The text of the Run Key option names Z: 2.13 in English, 2.19 in Spanish and
  # with the Italian patch.
  def test_pokemon_z_run_option
    { "by pressing the Z key." => "by pressing B.", "con la tecla Z." => "con la tecla B.", "con il tasto Z." => "con il tasto B." }.each do |old, new|
      out = RetrodexSource.apply("  text = \"Corre #{old}\"   \n", RetrodexPokeZ::OPTIONS, "test")
      assert_equal "  text = \"Corre #{new}\"   \n", out.sub("\#{RetrodexControls.label('B')}", "B")
    end
  end

  # R turned the page of the list and opened the search together.
  def test_pokemon_z_dex_search
    list = "         elsif Input.trigger?(Input::F5)\r\n           pbPlayDecisionSE()\r\n           pbDexSearch\r\n         end\r\n"
    out = RetrodexSource.apply(list, RetrodexPokeZ::DEX, "test")
    assert_includes out, "elsif Input.trigger?(Input::A) || RetrodexPokeZ.search_key?\r\n"
  end

  # The key with a "C" in two of its pictures becomes an A: on a phone or with a
  # controller, and only where the key is.
  def test_pokemon_z_key_pictures
    picture = Struct.new(:width, :paper, :filled) do
      def get_pixel(*) Color.new(*paper) end
      def fill_rect(x, y, w, h, _) filled << [x, y, w, h] end
    end
    drawn = lambda do |paper|
      b = picture.new(512, paper, [])
      RetrodexPokeZ.draw_key(b, 439, 304)
      b.filled
    end
    key = RetrodexPokeZ::KEY_PAPER
    assert_equal [439, 304, 12, 16], drawn.(key).first
    assert drawn.(key).all? { |x, y, w, h| x >= 439 && y >= 304 && x + w <= 451 && y + h <= 320 }
    assert_empty drawn.([90, 60, 40])
    $RETRODEX_DESKTOP = true
    RetrodexPad.stub(:connected?, false) { assert_empty drawn.(key) }
    RetrodexPad.stub(:connected?, true) { refute_empty drawn.(key) }
  ensure
    $RETRODEX_DESKTOP = nil
  end

  def test_desolation_dex_search
    list = "         elsif Input.trigger?(Input::Y)\r\n           pbPlayDecisionSE()\r\n           pbDexSearch\r\n         end\r\n"
    out = RetrodexSource.apply(list, RetrodexDesolation::DEX, "test")
    assert_includes out, "elsif Input.trigger?(Input::A) || RetrodexDesolation.search_key?\r\n"
  end

  def test_gs_vitro_unown_pad_delete
    pad = "      elsif Input.repeatex?(8) || Input.repeatex?(0x2E)\r\n        backspace\r\n"
    assert_includes RetrodexSource.apply(pad, RetrodexGSVitro::UNOWN, "test"), "|| Input.trigger?(Input::L)\r\n        backspace"
  end

  # A picture of one colour that refuses to be drawn outside its edges.
  class EdgePicture
    Font = Struct.new(:name, :size, :bold, :color)
    attr_reader :width, :height, :filled, :font
    def initialize(width, height) @width, @height, @filled, @font = width, height, [], Font.new("", 22, true, nil) end
    def get_pixel(x, y)
      raise "#{x},#{y} is outside" unless x.between?(0, width - 1) && y.between?(0, height - 1)
      Color.new(248, 248, 248)
    end
    def fill_rect(x, y, w, h, _) inside(x, y, w, h); @filled << [x, y, w, h] end
    def draw_text(x, y, w, h, *) @filled << [x, y, w, h] end
    def blt(*) end
    def clear() end
    def inside(x, y, w, h)
      raise "#{[x, y, w, h]} is outside" unless x >= 0 && y >= 0 && x + w <= width && y + h <= height
    end
  end
  KEY_SIZES = {
    "Titles/start" => [512, 10], "Titles/pokestart" => [178, 14], "Pictures/bagReg" => [44, 24], "Pictures/Storage/box" => [320, 296],
    "Pictures/Battle/infoButton" => [64, 32], "Pictures/Battle/shortBall" => [64, 32], "Pictures/Party/box_link" => [108, 36],
    "Pictures/Battle/battleFieldApp" => [80, 30], "Pictures/Battle/battlePulseDex" => [80, 30], "Pictures/Battle/cursor_shift" => [138, 46],
  }

  # Every key drawn in the games' pictures becomes the phone's, inside the
  # picture; on a keyboard the picture stays as it is.
  def test_drawn_keys
    saved = RetrodexControls.pictures.dup
    RetrodexControls.stub(:ink_offset, 0) do
      RetrodexDrawnKeys::GAMES.each do |game, pictures|
        pictures.each do |name, draw|
          next if name.include?("gameover")
          size = KEY_SIZES[name] || (name =~ /Battle|battleMegaEvo/ ? [96, 92] : [512, 384])
          size = [150, 92] if draw.equal?(RetrodexDrawnKeys::ACTION)
          size = [196, 46] if name.end_with?("cursor_shift") && %w[RetrodexFireAsh RetrodexReunion].include?(game)
          b = EdgePicture.new(*size)
          draw.call(b)
          next if name =~ /Pokedex\/?|pokedex|fieldapp|scentbg|jukeboxbg|mapbg|gearbg|bg_fr\z/ && b.filled.empty? # a disc is only drawn where one is
          refute_empty b.filled, "#{game}: #{name}"
        end
      end
    end
    RetrodexControls.pictures.clear
    RetrodexControls.stub(:game_title, "") { RetrodexReborn.stub(:game?, true) { RetrodexDrawnKeys.run } }
    change = RetrodexControls.pictures.find { |re, _| "Graphics/Pictures/Battle/battleFieldApp" =~ re }[1][2]
    drawn = -> { b = EdgePicture.new(80, 30); change.call(b); b.filled }
    refute_empty drawn.call
    $RETRODEX_DESKTOP = true
    RetrodexPad.stub(:connected?, false) { assert_empty drawn.call }
    RetrodexPad.stub(:connected?, true) { refute_empty drawn.call }
    assert(RetrodexControls.pictures.any? { |re, _| "Graphics/Pictures/PulseDex/Pulse_Muk" =~ re })
  ensure
    $RETRODEX_DESKTOP = nil
    RetrodexControls.pictures.replace(saved) if saved
  end

  def test_drawn_key_letters
    [RetrodexDrawnKeys::BIG, RetrodexDrawnKeys::SMALL].each do |letters|
      letters.each { |name, rows| assert_equal 1, rows.map(&:length).uniq.size, name }
    end
  end

  # Pokemon Z battle: the quick Poke Ball box names its key (S on PC, R here).
  def test_pokez_ball_key_picture
    assert_match RetrodexPokeZ::BALL_PICTURE, "Graphics/Pictures/shortBall.png"
    assert_match RetrodexPokeZ::BALL_PICTURE, "Graphics/Pictures/shortBall"
    refute_match RetrodexPokeZ::BALL_PICTURE, "Graphics/Pictures/shortBallX.png"
    assert RetrodexPokeZ.respond_to?(:draw_ball_key)
  end

  # Pokemon Perseida Beta 3.05 (Essentials BES-T, Ruby 1.8).
  def test_perseida_buttons
    apply = ->(code, name) { RetrodexSource.apply(code, RetrodexPerseida.const_get(name), "test") }
    keys = "      return [0x74] # F5\n  ITEMKEYSNAMES = [_INTL(\"F5\"),_INTL(\"F4\"),_INTL(\"F3\")]\n"
    assert_equal "      return [0x74,0x41] # F5, phone SELECT\n  ITEMKEYSNAMES = RetrodexPerseida.item_names\n", apply.(keys, :CONTROLS)
    assert_equal ["SELECT"], RetrodexPerseida.item_names
    map = "    if Input.trigger?(Input::B)\n      unless pbMapInterpreterRunning? || $game_system.menu_disabled\n" \
          "    if Input.trigger?(Input::A)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem && $PokemonSystem.runstyle==1\n" \
          "    elsif Input.trigger?(Input::X) && $Trainer.party.length>0\n    elsif Input.trigger?(Input::Z) && $Trainer.pokegear\n"
    out = apply.(map, :SCENE_MAP)
    assert_includes out, "    if Input.trigger?(Input::A)\n      unless pbMapInterpreterRunning?"
    assert_includes out, "    if Input.trigger?(Input::B)\n      if !pbMapInterpreterRunning?"
    assert_equal 2, out.scan("elsif RetrodexControls.keyboard? && Input").length
    menu = "if Input.trigger?(Input::F)\nif Input.trigger?(Input::M)\nif Input.trigger?(Input::T) && $game_switches[1]\n"
    assert_equal "if Input.trigger?(Input::F) || Input.trigger?(Input::A)\nif Input.trigger?(Input::M) || Input.trigger?(Input::L)\n" \
                 "if (Input.trigger?(Input::T) || Input.triggerex?(0x54)) && $game_switches[1]\n", apply.(menu, :MENU)
    assert_equal "registerCommand<registerCommands.size-1", apply.("registerCommand!=registerCommands.size", :BAG)
  end

  # Both options are only for a PC with its keyboard; the list stays valid Ruby.
  def test_perseida_options
    code = "[\n       EnumOption.new(_INTL(\"Tecla Correr\"),[1,2],\n          proc { 1 },\n          proc {|value|\n             if value\n" \
           "               $PokemonGlobal.runtoggle=false if $PokemonGlobal\n             end\n          }\n       ),\n" \
           "       EnumOption.new(_INTL(\"Input de Texto\"),[1,2],\n         proc { $PokemonSystem.input },\n         proc {|value| $PokemonSystem.input=value }\n       ),\n       3]\n"
    out = RetrodexSource.apply(code, RetrodexPerseida::OPTIONS, "test")
    host = Module.new { def self._INTL(s) s end }
    host.const_set(:EnumOption, Struct.new(:name, :values, :get, :set))
    assert_equal [3], host.module_eval(out)
  end

  def test_perseida_errors
    battler = "  def pbEffectsOnDealingDamage(move,user,target,damage)\n          @battle.field.effects[PBEffects::HoneyTerrain]=0\n" \
              "  def pbEffectsAfterHit(user,target,thismove,turneffects)\n" \
              "  def pbProcessMoveAgainstTarget(thismove,user,target,numhits,turneffects,nocheck=false,alltargets=nil,showanimation=true,dancercheck=false)\n    realnumhits=0\n"
    out = RetrodexSource.apply(battler, RetrodexPerseida::BUGS.assoc("PokeBattle_Battler")[1], "test")
    refute_includes out, "HoneyTerrain"
    ["    attacker=target\n", "    showMessages=true\n", "    originalTarget=target\n"].each { |line| assert_includes out, line }
    assert_equal "DulceR = rand(6)\nif battler.battle.pbIsOpposing?(battler.index)",
                 RetrodexSource.apply("DulceR = rand(5)\nif scene.pbIsOpposing?(attacker.index)", RetrodexPerseida::BUGS.assoc("PItem_ItemEffects")[1], "test")
    assert_equal "  if false\n    pbCueBGM(bikebgm,0.5)\n", RetrodexSource.apply("  if bikebgm\n    pbCueBGM(bikebgm,0.5)\n", RetrodexPerseida::BUGS.assoc("PField_Field")[1], "test")
  end

  # Pokemon Infinite Fusion 6.9.5 (Essentials 19.1).
  def test_infinite_fusion_buttons
    pad = Class.new { attr_accessor :down; %i[trigger? press? repeat? release?].each { |m| define_method(m) { |b| b == down } } }
    pad.prepend(RetrodexInfiniteFusion::Buttons)
    pad = pad.new
    at = ->(key, ask) { pad.down = key; [pad.trigger?(ask), pad.press?(ask)] }
    assert_equal [true, true], at.(Input::Z, Input::X)
    assert_equal [true, true], at.(Input::X, Input::Z)
    assert_equal [false, false], at.(Input::Z, Input::Z)
    assert_equal [true, true], at.(Input::B, Input::B)
    # The Magic Boots: R is Ctrl, only with them on.
    assert_equal [false, false], at.(Input::R, Input::CTRL)
    $DEBUG = true
    assert_equal [false, true], at.(Input::R, Input::CTRL)
  ensure
    $DEBUG = false
  end

  def test_infinite_fusion_data_cover
    key = [1, 200, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 255]
    [0, 1, 15, 16, 65_535, 65_536, 65_537, 140_003].each do |size|
      data = Random.new(size).bytes(size)
      slow = data.bytes.each_with_index.map { |b, i| b ^ key[i % 16] }.pack("C*")
      assert_equal slow, RetrodexInfiniteFusion.xor(data, key)
    end
  end

  def test_infinite_fusion_drawings
    Dir.mktmpdir do |dir|
      credits = File.join(dir, "credits.csv")
      File.binwrite(credits, "1,Ann,main\n1.2,Bob,main,\n1.2a,Cid,alt,\r\n1.25,Dan,main\n11.2,Eva,main\n")
      assert_equal({ "" => "main", "a" => "alt" }, RetrodexInfiniteFusion.variants(credits, "1.2"))
      assert_equal "Cid", RetrodexInfiniteFusion.credit(credits, "1.2a")[1]
      assert_equal false, RetrodexInfiniteFusion.credit(credits, "1.3")
      assert_nil RetrodexInfiniteFusion.credit(File.join(dir, "none"), "1.3")
      list = File.join(dir, "drawn")
      File.binwrite(list, "12.34.png\n12.34a.png\r\n2.1.png\nreadme\n")
      assert_equal({ B34H12: ["", "a"], B1H2: [""] }, RetrodexInfiniteFusion.drawn(list))
      assert_equal [34 * 576 + 12, 34 * 576 + 12, 576 + 2], RetrodexInfiniteFusion.fusions(list, 576)
      assert RetrodexInfiniteFusion.recent?(list)
      File.utime(Time.now, Time.now - 8 * 24 * 3600, list)
      refute RetrodexInfiniteFusion.recent?(list)
    end
  end

  # A variant that is not in its sheet yet: the main drawing, never nothing.
  def test_infinite_fusion_no_invisible_pokemon
    picture = ->(alpha) { Class.new { define_method(:get_pixel) { |*| Color.new(0, 0, 0, alpha) }; def width = 8; def height = 8 }.new }
    full, blank = picture.(255), picture.(0)
    sprite = Struct.new(:type, :alt_letter)
    sheets = Struct.new(:by) { def load_bitmap_from_spritesheet(s) by[s.alt_letter] end }
    draw = ->(type, letter, by) { RetrodexInfiniteFusion.drawing(sheets.new(by), sprite.new(type, letter)) }
    assert_same full, draw.(:BASE, "a", { "a" => full })
    assert_same full, draw.(:BASE, "a", { "a" => blank, "" => full })
    assert_same blank, draw.(:BASE, "a", { "a" => blank, "" => blank })
    assert_nil draw.(:CUSTOM, "", { "" => blank })
  end

  def test_infinite_fusion_dead_network
    mod = RetrodexInfiniteFusion
    now = 0
    mod.stub(:clock, -> { now }) do
      assert mod.answers?("not an address")
      mod.silent!
      refute mod.answers?("https://example.com/a")
      now = mod::SILENCE + 1
      assert mod.answers?("not an address")
    end
  ensure
    mod.instance_variable_set(:@silent, nil)
  end

  def test_infinite_fusion_texts
    row = ->(s) { RetrodexKeyTexts::GAMES['RetrodexInfiniteFusion'].inject(s) { |x, (re, to)| x.gsub(re, to) } }
    assert_equal "Hold B to run or set autorun in the options menu.", row.("Press 'Z' to run or set autorun in the options menu.")
    assert_equal "Trainer Tips: Hold B to run, press X or START\nfor the menu.", row.("Trainer Tips: You can change the game's control by\npressing F1.")
    assert_equal "as long as you hold R.", row.("as long as you press the CTRL key.")
    assert_equal %w[en es fr it], RetrodexInfiniteFusion::ROWS.keys.sort
    assert_equal [8], RetrodexInfiniteFusion::ROWS.values.map(&:length).uniq
    refute RetrodexInfiniteFusion.game?
    RetrodexControls.stub(:game_title, "infinitefusion") { assert RetrodexInfiniteFusion.game? }
  end

  # Pokemon Solar Eclipse 1.12.1 (Essentials 19.1, EBDX). Each error is seen
  # first with the game's own line, then gone with the changed one.
  def solar_eclipse(name, code)
    RetrodexSolarEclipse::BUGS.select { |n, _| n == name }.each { |_, list| code = RetrodexSource.apply(code, list, name) || code }
    code
  end

  # before: what the original ends with; after: the changed one's result.
  def assert_mended(name, code, error, after = nil)
    assert_raises(error) { yield code }
    now = solar_eclipse(name, code)
    refute_equal code, now
    after.nil? ? yield(now) : assert_equal(after, yield(now))
  end

  def test_solareclipse_game
    ["Pokemon Solar Eclipse", "Pok\u00e9mon Solar Eclipse 1.12.1"].each { |t| RetrodexControls.stub(:game_title, t) { assert RetrodexSolarEclipse.game? } }
    ["Pokemon Solar Light", "Pokemon Eclipse", "Pokemon Flame", ""].each { |t| RetrodexControls.stub(:game_title, t) { refute RetrodexSolarEclipse.game? } }
    assert_equal 1, RetrodexSolarEclipse::ROWS.values.map { |r| r.map(&:first) }.uniq.size
  end

  def test_solareclipse_anger_shell
    code = <<~'RUBY'
      BattleHandlers::AbilityOnHPDroppedBelowHalf.add(:ANGERSHELL,
        proc { |ability,battler,battle|
          next if !move.damagingMove?
          battle.pbShowAbilitySplash(battler,true)
          battle.pbHideAbilitySplash(battler)
          showAnim = true
          battle.pbShowAbilitySplash(target)
          [:ATTACK].each do |stat|
            if target.pbRaiseStatStage(stat, 1, user, showAnim)
              showAnim = false
            end
          end
          battle.pbHideAbilitySplash(target)
        }
      )

      BattleHandlers::TargetAbilityOnHit.add(:ELECTROMORPHOSIS,nil)
      BattleHandlers::AbilityOnHPDroppedBelowHalf[:ANGERSHELL]
    RUBY
    table = Class.new(Hash) { def add(k, v) self[k] = v end }
    log = []
    battle = Object.new
    %i[pbShowAbilitySplash pbHideAbilitySplash].each { |m| battle.define_singleton_method(m) { |b, *_| log << [m, b.class] } }
    klawf = Class.new { define_method(:pbRaiseStatStage) { |*a| log << [a[0], a[2].equal?(self)]; true } }.new
    run = lambda do |text|
      Object.const_set(:BattleHandlers, Module.new { const_set(:AbilityOnHPDroppedBelowHalf, table.new); const_set(:TargetAbilityOnHit, table.new) })
      eval(text).call(:ANGERSHELL, klawf, battle)
    ensure
      Object.send(:remove_const, :BattleHandlers)
    end
    # Its last lines follow two lists of statistics: here one is enough.
    code = code.sub("          end\n          battle.pbHide", "          end\n          battle.pbHide")
    assert_mended("BattleHandlers_Abilities", code, NameError, false, &run)
    assert_equal [[:pbShowAbilitySplash, klawf.class], [:ATTACK, true], [:pbHideAbilitySplash, klawf.class]], log
  end

  def test_solareclipse_ability_shield
    code = <<-'RUBY'
      if true
        itemname = GameData::Item.get(target.item).name
        @battle.pbDisplay(_INTL("{1}'s Ability is protected by the effects of its {2}!",b.pbThis,itemname))
      end
    RUBY
    item = Module.new { const_set(:Item, Class.new { def self.get(i) Struct.new(:name).new("the #{i}") end }) }
    b = Struct.new(:item, :pbThis).new(:ABILITYSHIELD, "Klawf")
    Object.const_set(:GameData, item)
    shown = []
    battle = Object.new
    battle.define_singleton_method(:pbDisplay) { |t| shown << t }
    place = Object.new
    place.define_singleton_method(:_INTL) { |_, *a| a.join(" ") }
    assert_mended("BattleHandlers_Abilities", code, NameError) { |t| place.instance_eval("->(b, battle) {\n#{t}\n}").call(b, battle) }
    assert_equal ["Klawf the ABILITYSHIELD"], shown
  ensure
    Object.send(:remove_const, :GameData)
  end

  def test_solareclipse_jaboca_and_rowap
    berry = <<-'RUBY'
    amt = user.totalhp / 8
    if battler.hasActiveAbility?(:RIPEN)
      battle.pbShowAbilitySplash(battler)
      amt *= 2
    end
    battle.pbCommonAnimation("EatBerry", target)
    battle.pbHideAbilitySplash(battler) if battler.hasActiveAbility?(:RIPEN)
    RUBY
    # The berries that lessen a blow have the same words, and there they are right.
    right = "    if battler.hasActiveAbility?(:RIPEN)\n      battle.pbHideAbilitySplash(battler) if battler.hasActiveAbility?(:RIPEN)\n"
    now = solar_eclipse("BattleHandlers_Items", right + berry + berry)
    assert now.start_with?(right)
    refute_includes now[right.size..-1], "battler"
    log = []
    battle = Object.new
    %i[pbShowAbilitySplash pbHideAbilitySplash pbCommonAnimation].each { |m| battle.define_singleton_method(m) { |*a| log << m } }
    holder = Struct.new(:ripen) { def hasActiveAbility?(_) ripen end }
    user = Struct.new(:totalhp).new(80)
    run = ->(text, h) { eval("->(user, target, battle) {\n#{text}\namt }").call(user, holder.new(h), battle) }
    assert_raises(NameError) { run.(berry, false) }
    berry2 = now[right.size, now.size].lines.first(7).join
    assert_equal [10, 20], [run.(berry2, false), run.(berry2, true)]
    assert_equal %i[pbCommonAnimation pbShowAbilitySplash pbCommonAnimation pbHideAbilitySplash], log
  end

  def test_solareclipse_red_card
    Object.const_set(:PokeBattle_SceneConstants, Module.new { const_set(:USE_ABILITY_SPLASH, true) })
    assert_mended("BattleHandlers_Items", "      if Battle::Scene::USE_ABILITY_SPLASH\n  :splash\nend\n", NameError, :splash) { |t| eval(t) }
  ensure
    Object.send(:remove_const, :PokeBattle_SceneConstants)
  end

  def test_solareclipse_synchronize
    code = <<-'RUBY'
  def pbCanInflict?(user)
    if @safeguard &&
       !(user && user.hasActiveAbility?(:INFILTRATOR))
      return false
    end
    return true
  end

  def pbCanSynchronizeStatus?(newStatus,target)
    if @safeguard &&
       !(user && user.hasActiveAbility?(:INFILTRATOR))
      return false
    end
    return true
  end

  #=============================================================================
  # Generalised infliction of status problem
    RUBY
    foe = Struct.new(:through) { def hasActiveAbility?(_) through end }
    run = ->(t, through = false) { Class.new { def initialize; @safeguard = true end; class_eval(t) }.new.pbCanSynchronizeStatus?(:BURN, foe.new(through)) }
    assert_mended("Battler_Statuses", code, NameError, false, &run)
    now = solar_eclipse("Battler_Statuses", code)
    assert run.(now, true)
    assert_includes now, "def pbCanInflict?(user)\n    if @safeguard &&\n       !(user && user.has"
  end

  def test_solareclipse_disobedience
    code = "  def pbDisobey(choice,badgeLevel)\n    b = 0\n    if !forced\n      b = ((@level+badgeLevel)*@battle.pbRandom(256)/256).floor\n    end\n    b\n  end\n"
    battle = Object.new
    def battle.pbRandom(_) 128 end
    assert_mended("Battler_UseMove_SuccessChecks", code, NameError, 35) do |t|
      Class.new { class_eval(t) }.new.tap { |b| b.instance_variable_set(:@level, 50); b.instance_variable_set(:@battle, battle) }.pbDisobey(nil, 20)
    end
  end

  # Not an error but a method nobody calls: the evasion counted all the same.
  def test_solareclipse_sacred_sword
    code = "  def pbCalcAccuracyMultipliers(user,target,multipliers)\n    super\n    modifiers[:evasion_stage] = 0\n  end\n"
    base = Class.new { def pbCalcAccuracyModifiers(user, target, modifiers) modifiers[:evasion_stage] = 6 end }
    stage = ->(t) { {}.tap { |m| Class.new(base) { class_eval(t) }.new.pbCalcAccuracyModifiers(nil, nil, m) }[:evasion_stage] }
    assert_equal 6, stage.(code)
    assert_equal 0, stage.(solar_eclipse("Move_Effects_080-0FF", code))
  end

  def test_solareclipse_chilly_reception_shed_tail_doodle
    moves = (1..2).map { |i| "  def comes_in#{i}(user)\n    @battle.pbOnBattlerEnteringBattle(user.index)\n  end\n" }.join
    doodle = <<-'RUBY'
  def doodle(user, oldAbil)
    @battle.eachSameSideBattler(user).each do |b|
        b.pbOnLosingAbility(oldAbil)
        b.pbTriggerAbilityOnGainingIt
    end
  end
    RUBY
    log = []
    b = Object.new
    b.define_singleton_method(:index) { 0 }
    b.define_singleton_method(:pbEffectsOnSwitchIn) { |come = false| log << [:in, come] }
    b.define_singleton_method(:pbOnAbilityChanged) { |old| log << old }
    battle = Object.new
    # As in the game: it needs a block, and has none to give back.
    battle.define_singleton_method(:eachSameSideBattler) { |_, &blk| blk.call(b) }
    make = ->(t) { Class.new { class_eval(t) }.new.tap { |m| m.instance_variable_set(:@battle, battle) } }
    assert_mended("Move_Effects_180-1FF", moves + doodle, NoMethodError) { |t| make.(t).comes_in1(b) }
    old = make.(moves + doodle)
    assert_raises(NoMethodError) { old.comes_in2(b) }
    assert_raises(NoMethodError) { old.doodle(b, :BLAZE) }
    log.clear
    now = make.(solar_eclipse("Move_Effects_180-1FF", moves + doodle))
    now.comes_in1(b); now.comes_in2(b); now.doodle(b, :BLAZE)
    assert_equal [[:in, true], [:in, true], :BLAZE, [:in, false]], log
  end

  def test_solareclipse_trainers_choices
    battle = Object.new
    def battle.pbAbleNonActiveCount(_) 2 end
    user = Struct.new(:index).new(1)
    able = ->(t) { eval("@battle = battle; #{t}", binding) }
    assert_mended("AI_Move_EffectScores", "@battle.pbTeamAbleNonActiveCount(user.index) > 1", NoMethodError, true, &able)
    target, stat, score = Struct.new(:stages).new({ DEFENSE: 2 }), :DEFENSE, 100
    surge = ->(t) { eval("s = score; #{t}", binding); binding.eval("score") }
    assert_mended("AI_Move_EffectScores_Gen8", "s += 50 if targets.stages[stat] > 1", NameError, 100, &surge)
    pkmn = Object.new
    def pkmn.hasAbility?(a) a == :LEVITATE end
    assert_mended("AI_Switch", "!pkmn.hasActiveAbility?(:LEVITATE)", NoMethodError, false) { |t| eval(t) }
    code = "  def pbCalcTypeModPokemon(battlerThis,_battlerOther)\n    mod2 = target.to_f\n      mod2 = mod2.to_f / Effectivenesss::NORMAL_EFFECTIVE\n  end\n"
    Object.const_set(:Effectiveness, Module.new { const_set(:NORMAL_EFFECTIVE, 8) })
    assert_mended("AI_Move_Utilities", code, NameError, 2.0) { |t| Class.new { class_eval(t) }.new.pbCalcTypeModPokemon(nil, 16) }
  ensure
    Object.send(:remove_const, :Effectiveness) if Object.const_defined?(:Effectiveness, false)
  end

  def test_solareclipse_boss_beaten
    foe = Struct.new(:index, :gone) { def fainted?; gone; end }
    line = RetrodexSolarEclipse::BOSS[0][0]
    place = Object.new
    place.define_singleton_method(:battlers) { [foe.new(0), foe.new(1, true), foe.new(2), foe.new(3, false)] }
    run = ->(t) { place.instance_eval("battler = self.battlers[1]\n#{t}\nbattler.index") }
    assert_raises(NoMethodError) { run.(line) }
    now = RetrodexSource.apply(line, RetrodexSolarEclipse::BOSS, "boss")
    assert_equal 3, run.(now)
    place.define_singleton_method(:battlers) { [foe.new(0), foe.new(1, true)] }
    assert_equal 1, run.(now)
  end

  def test_solareclipse_cards_and_forms
    code = "      playerTurn, n = true, 0\n      loop do\n        n += 1\n        break if n == 2\n          playerTurn = !playerTurn\n          continue\n      end\n      playerTurn\n"
    assert_mended("Minigame_TripleTriad", code, NameError, false) { |t| eval(t) }
    place = Object.new
    def place._INTL(t, *a) t.sub("{1}", a[0]) end
    def place.pbMessage(t) t end
    card = "          pbDisplayPaused(_INTL(\"The {1} card? Oh, no. I can't buy that.\",\"Mew\"))\n"
    assert_mended("Minigame_TripleTriad", card, NoMethodError, "The Mew card? Oh, no. I can't buy that.") { |t| place.instance_eval(t) }
    def place.pbLearnMove(pkmn, move, known = false) [pkmn, move, known] end
    pkmn = Struct.new(:numMoves).new(0)
    form = "pbLearnMove(:CONFUSION) if pkmn.numMoves == 0\n"
    assert_mended("FormHandlers", form * 2, ArgumentError, [pkmn, :CONFUSION, true]) { |t| place.instance_exec(pkmn) { |k| eval(t.gsub("pkmn", "k")) } }
  end

  # The names of the buttons where the characters say which key to press.
  def test_solareclipse_buttons_named
    mod = RetrodexSolarEclipse
    system = Class.new { def controlinput; 0; end; def game_control_code(_) [0x5A] end; prepend mod::Actions }.new
    keys = Module.new { def self.key_name(c) { 0x5A => "Z" }[c] || "?" end; singleton_class.prepend mod::KeyNames }
    # The line of the events: the letter of the key when "Gamepad" is chosen.
    say = lambda do |action, letter|
      x = keys.key_name(system.game_control_code(action)[0])
      x = letter if system.controlinput && system.controlinput < 1
      x
    end
    RetrodexControls.stub(:keyboard?, true) { assert_equal "Z", say.("Cancel", "Z") }
    RetrodexControls.stub(:keyboard?, false) do
      assert_equal %w[A B X Y L L R], ["Action", "Cancel", "Menu", "Ready Menu", "Quick Save", "Scroll Up", "Scroll Down"].map { |a| say.(a, "Z") }
      assert_equal "Z", say.("Somersault", "Z").sub("?", "Z")
      begin
        $game_map = Struct.new(:map_id).new(mod::FOLLOWER_MAP)
        assert_equal %w[SELECT R], [say.("Scroll Up", "A"), say.("Scroll Down", "S")]
      ensure
        $game_map = nil
      end
    end
  end

  def test_solareclipse_quick_heal
    command = ->(key) { RPG::EventCommand.new(111, 0, [12, "Input.press?(Input::#{key})"]) }
    event = ->(name, *list) { Struct.new(:name, :list).new(name, list) }
    nurse, other = command.("CTRL"), command.("CTRL")
    RetrodexSolarEclipse.fix_nurse([nil, event.("NurseJoy", nurse, RPG::EventCommand.new(101, 0, ["Hi"])), event.("TV", other)])
    assert_equal ["RetrodexSolarEclipse.quick_heal?", "Input.press?(Input::CTRL)"], [nurse, other].map { |c| c.parameters[1] }
    heal = ->(pc, *down) { Input.down = down; RetrodexControls.stub(:keyboard?, pc) { eval(nurse.parameters[1]) } }
    assert_equal [true, false, true, false], [heal.(false, Input::B), heal.(true, Input::B), heal.(true, Input::CTRL), heal.(false)]
    text = "talk to the nurse while holding \\c[1]Ctrl\\c[0], you'll"
    row = SRC[/'RetrodexSolarEclipse' => \[\n(.*?)\n\t\t\],/m, 1] or flunk "no texts"
    re, to = eval("[#{row}]")[0]
    assert_equal text.sub("Ctrl", "B"), text.sub(re, to)
  ensure
    Input.down = []
  end

  # No option that listens to a keyboard where there is none.
  def test_solareclipse_options
    code = <<-'RUBY'
  def itemCount
    return @options.length+2
  end
  def drawItem(index)
    optionname=nil
    if index==@options.length+1
      :cancel
    elsif index==@options.length
      :controls
    end
  end
  def list
    [  EnumOption.new(_INTL("Menu Frame"),[]),
       EnumOption.new(_INTL("Text Entry"),[1,2],
         proc { $PokemonSystem.textinput },
         proc { |value| $PokemonSystem.textinput = value }
       ),
       EnumOption.new(_INTL("Control Input"),[1,2],
         proc { $PokemonSystem.controlinput },
         proc { |value| $PokemonSystem.controlinput = value }
       ),
       EnumOption.new(_INTL("Screen Size"),[3],
         proc { [$PokemonSystem.screensize,4].min },
         proc { |value|
           if true
             pbSetResizeFactor($PokemonSystem.screensize)
           end
         }
       )
    ]
  end
  def chosen(index)
    loop do
          break if @sprites["option"].index==@PokemonOptions.length+1
          return :stays
    end
    :out
  end
  def help
      if @optionIndex==@PokemonOptions.length+1
        :exit
      end
  end
    RUBY
    option = Struct.new(:name, :values, :get, :set)
    page = lambda do |text|
      k = Class.new { const_set(:EnumOption, option); def _INTL(t) t end }
      k.class_eval(text.gsub("EnumOption", "self.class::EnumOption"))
      k.new.tap do |p|
        list = p.list
        p.instance_variable_set(:@options, list)
        p.instance_variable_set(:@PokemonOptions, list)
        p.instance_variable_set(:@optionIndex, list.size)
        p.instance_variable_set(:@sprites, { "option" => Struct.new(:index).new(list.size) })
      end
    end
    look = ->(p) { [p.list.map(&:name), p.itemCount, p.drawItem(p.list.size), p.chosen(0), p.help] }
    full = [["Menu Frame", "Text Entry", "Control Input", "Screen Size"], 6, :controls, :stays, nil]
    now = RetrodexSource.apply(code, RetrodexSolarEclipse::OPTIONS, "options") or flunk RetrodexSource::LOG.last
    RetrodexControls.stub(:keyboard?, true) { assert_equal [full, full], [look.(page.(code)), look.(page.(now))] }
    RetrodexControls.stub(:keyboard?, false) do
      assert_equal full, look.(page.(code))
      assert_equal [["Menu Frame"], 2, :cancel, :out, :exit], look.(page.(now))
    end
    # A save that had chosen the keyboard for the names.
    line = "  if ($PokemonSystem.textinput==1 rescue false)\n:keys else :letters end"
    now = RetrodexSource.apply(line, RetrodexSolarEclipse::LETTERS, "names")
    before, $PokemonSystem = $PokemonSystem, Struct.new(:textinput).new(1)
    assert_equal :keys, eval(line)
    assert_equal %i[letters keys], [false, true].map { |k| RetrodexControls.stub(:keyboard?, k) { eval(now) } }
  ensure
    $PokemonSystem = before if $PokemonSystem.respond_to?(:textinput)
  end

  # The phone's buttons over the pictures that name a key, inside their box.
  def test_solareclipse_pictures
    mod = RetrodexSolarEclipse
    read = lambda do |name|
      said = []
      note = ->(_, x, y, w, h, from, key, _) { said << key; assert x >= 0 && from >= 0 && from < 512 && x + w <= 512 && y + h <= 376, name }
      RetrodexFlameIce.stub(:word, note) { RetrodexAnil.stub(:cover, nil) { mod::PICTURES["Pictures/#{name}"].call(nil) } }
      said
    end
    assert_equal %w[B A X], read.("Pokedex/list_overlay")
    assert_equal %w[B X], read.("Trainer Card/card_overlay")
    assert_equal %w[L R], read.("GenderSelection/bgOverlay2")
    assert_equal %w[A], read.("colourBG")
    ["outfitBG", "DayCareChecker/overlay", "Pokedex/overlay_area_1", "Trainer Card/card_overlay_4"].each { |n| assert_equal %w[B], read.(n) }
    assert_equal 30, mod::PICTURES.size
    assert mod::PICTURES.values.all?
    path = RetrodexAfricanvs.picture("Pictures/Trainer Card/card_overlay")
    assert_equal [true, false], ["Graphics/Pictures/Trainer Card/card_overlay", "Graphics/Pictures/Trainer Card/card_overlay_1"].map { |f| f.match?(path) }
  end

  def test_solareclipse_pages_on_l_and_r
    mod = RetrodexSolarEclipse
    input = Module.new { class << self; attr_accessor :down; def trigger?(b) down.include?(b) end; alias press? trigger?; alias repeat? trigger?; alias release? trigger?; end }
    mod.page_buttons(input)
    # What hooks the same methods by alias afterwards does not call itself.
    class << input; alias_method :before, :trigger?; def trigger?(b) before(b) end; end
    l, r, x, y = Input::L, Input::R, Input::X, Input::Y
    hits = ->(*down) { input.down = down; [x, y, l, r].select { |b| input.trigger?(b) } }
    RetrodexControls.stub(:keyboard?, true) { assert_equal [[l], [r]], [hits.(l), hits.(r)] }
    RetrodexControls.stub(:keyboard?, false) do
      assert_equal [[x, l], [y, r], [x]], [hits.(l), hits.(r), hits.(x)]
      # Speed: R does nothing to it while a page listens to JUMPDOWN.
      frame = ->(page) { now = !mod.paging?; input.trigger?(y) if page; now }
      3.times { frame.(false) }
      assert_equal [true, false, false, false, true, true], [true, true, false, false, false, false].map(&frame)
      # On the map L saves: the follower listens to SELECT alone.
      Input.down = [Input::X]
      assert mod.follower_key?(Input::X)
    end
    speed = RetrodexSource.apply("    if $CanToggle\n      if trigger?(Input::AUX2)\n", mod::SPEED_UP, "speed")
    assert_includes speed, "if !RetrodexSolarEclipse.paging? && trigger?(Input::AUX2)"
  ensure
    Input.down = []
  end

  # Pokemon Flame and Pokemon Ice 2.5 (Essentials 19.1, EBDX).
  def flame_ice(name, list) = ->(code) { RetrodexSource.apply(code, list.is_a?(Symbol) ? RetrodexFlameIce.const_get(list) : list, name) }

  def test_flameice_types
    code = "  def pbHasType?(type)\n    return false if !type\n    activeTypes = pbTypes(true)\n    return activeTypes.include?(GameData::Type.get(type).id)\n  end\n"
    host = Class.new { def pbTypes(_) = %i[GRASS POISON] }
    types = Module.new { def self.try_get(t) = t == :NONE ? nil : Struct.new(:id).new(t) }
    host.const_set(:GameData, Module.new.tap { |m| m.const_set(:Type, types) })
    host.class_eval(flame_ice("battler", RetrodexFlameIce::BUGS.assoc("PokeBattle_Battler")[1]).(code))
    b = host.new
    assert b.pbHasType?(:GRASS)
    refute b.pbHasType?(:FIRE)
    assert b.pbHasType?(:FIRE, :POISON)
    refute b.pbHasType?(:FIRE, :NONE)
    refute b.pbHasType?(nil)
  end

  def test_flameice_battle_errors
    fix = ->(script, code) { flame_ice(script, RetrodexFlameIce::BUGS.assoc(script)[1]).(code) }
    assert_equal "  def pbCalcAccuracyModifiers(user,target,modifiers)\n    super\n    modifiers[:evasion_stage] = 0\n",
                 fix.("Move_Effects_080-0FF", "  def pbCalcAccuracyMultipliers(user,target,multipliers)\n    super\n    modifiers[:evasion_stage] = 0\n")
    assert_equal "newForm = (user.form+1)%2", fix.("Move_Effects_000-07F", "newForm = (user.Form+1)%2")
    assert_equal "next if !pkmn.hasType?(:FLYING) && !pkmn.hasAbility?(:LEVITATE)",
                 fix.("AI_Switch", "next if !pkmn.hasType?(:FLYING) && !pkmn.hasActiveAbility?(:LEVITATE)")
    assert_equal "  def pbCalcTypeModPokemon(battlerThis,target)\nmod2.to_f / Effectiveness::NORMAL_EFFECTIVE",
                 fix.("AI_Move_Utilities", "  def pbCalcTypeModPokemon(battlerThis,_battlerOther)\nmod2.to_f / Effectivenesss::NORMAL_EFFECTIVE")
    assert_equal "p && p.hasType?(type)", fix.("Trainer", "p && p.hasType(type)")
    assert_equal "a.x += (1)*0.1\na.y += (2)*0.1", flame_ice("wave", :WAVE).("a.x += (1)*0.1 + BubbleSplash\na.y += (2)*0.1 - BubbleSplash")
  end

  # Essentials 19 has two scripts called "Trainer": the one with the text is changed.
  def test_two_scripts_with_one_name
    before = $RGSS_SCRIPTS
    $RGSS_SCRIPTS = [[0, "Trainer", "", "class Data\r\nend"], [0, "Trainer", "", "p &&\r\np.hasType(type)"], [0, "Trainer", "", "x"]]
    changes = [["p &&\np.hasType(type)", "p.hasType?(type)"]]
    assert RetrodexSource.patch_script("Trainer", "test", changes)
    assert_equal ["class Data\r\nend", "p.hasType?(type)", "x"], $RGSS_SCRIPTS.map { |s| s[3] }
    refute RetrodexSource.patch_script("Trainer", "test", changes)
  ensure
    $RGSS_SCRIPTS = before
  end

  # The same piece of the tileset as before, worked out once a tile.
  def test_flameice_trees
    body = "  def getRegularTile(sprite,id)\n      rect = Rect.new(((id - 384)&7)*@tileSrcWidth,((id - 384)>>3)*@tileSrcHeight,\n         @tileSrcWidth,@tileSrcHeight)\n      rect = TileWrap::getWrappedRect(rect) if @shouldWrap\n      sprite.src_rect = rect\n  end\n"
    make = lambda do |code|
      host = Class.new do
        attr_writer :shouldWrap
        def initialize = @tileSrcWidth = @tileSrcHeight = 32
      end
      host.const_set(:Rect, Struct.new(:x, :y, :width, :height))
      wrap = Module.new { class << self; attr_accessor :asked; end }
      wrap.define_singleton_method(:getWrappedRect) { |r| self.asked = asked.to_i + 1; host::Rect.new(r.x + 256, r.y % 64, 32, 32) }
      host.const_set(:TileWrap, wrap)
      host.class_eval(code)
      host
    end
    old, new = make.(body), make.(flame_ice("trees", :TREES).(body))
    a, b = old.new, new.new
    [false, true, false, true].each do |wrap|
      a.shouldWrap = b.shouldWrap = wrap
      [384, 391, 392, 1500, 384].each do |id|
        x, y = Struct.new(:src_rect).new, Struct.new(:src_rect).new
        a.getRegularTile(x, id)
        b.getRegularTile(y, id)
        assert_equal x.src_rect.to_a, y.src_rect.to_a, "#{id} #{wrap}"
      end
    end
    assert_equal [10, 4], [old::TileWrap.asked, new::TileWrap.asked]
  end

  # One picture for the maps with the same tall tileset, never freed while shown.
  def test_flameice_tilesets
    picture = Struct.new(:name, :tall) do
      def dispose = @gone = true
      def disposed? = !!@gone
    end
    map = Class.new do
      attr_reader :tileset
      def tileset=(v)
        @shouldWrap = v.tall
        @tileset = v.tall ? v.dup.tap { |b| b.tall = false } : v
        v.dispose if v.tall
      end
      def shouldWrap = @shouldWrap
    end
    loader = Class.new do
      attr_reader :map
      def initialize(m) = @tilemap = @map = m
      def tileset = @tilemap.tileset
      def tileset=(v)
        @tilemap.tileset = v
      end
    end
    read = []
    get = ->(name) { read << name; picture.new(name, name != "Small") }
    mod = RetrodexFlameIce
    mod.instance_variable_set(:@tilesets, nil)
    show = ->(name) { loader.new(map.new).tap { |l| mod.tileset(l, name) } }
    mod.define_singleton_method(:pbGetTileset, &get)
    begin
      a, b = show.("Outdoor"), show.("Outdoor")
      assert_same a.tileset, b.tileset
      assert_equal [true, true, ["Outdoor"]], [a.map.shouldWrap, b.map.shouldWrap, read]
      mod.free_tileset(a.tileset)
      refute b.tileset.disposed?
      mod.free_tileset(b.tileset)
      refute b.tileset.disposed? # for the way back
      house = show.("Small")
      assert_equal [false, false], [house.map.shouldWrap, b.tileset.disposed?]
      mod.free_tileset(house.tileset)
      assert house.tileset.disposed?
      c = show.("Outdoor")
      assert_same b.tileset, c.tileset
      cave = show.("Cave")
      mod.free_tileset(c.tileset)
      refute c.tileset.disposed? # two are kept
      mod.free_tileset(cave.tileset)
      snow = show.("Snow")
      assert_equal [true, false, false], [c, cave, snow].map { |l| l.tileset.disposed? }
      d, e = show.("Cave"), show.("Outdoor") # three on the screen at once
      assert_equal [false] * 3, [d, e, snow].map { |l| l.tileset.disposed? }
      mod.free_tileset(snow.tileset)
      assert_equal [true, false, false], [snow, d, e].map { |l| l.tileset.disposed? }
      d.tileset.dispose # as F12 does
      again = show.("Cave")
      refute again.tileset.disposed?
      assert_equal %w[Outdoor Small Cave Snow Outdoor Cave], read
    end
  ensure
    mod.instance_variable_set(:@tilesets, nil)
    mod.singleton_class.send(:remove_method, :pbGetTileset)
  end

  def test_flameice_fogs
    mod = RetrodexFlameIce
    scene = "  def createSpritesets\n    @spritesetGlobal = Spriteset_Global.new\n    @spritesets = {}\n  end\n"
    now = flame_ice("Scene_Map", :FOGS).(scene)
    assert_includes now, "RetrodexFlameIce.fogs($game_map.map_id)"
    assert_equal scene.lines.size, now.lines.size
    # 1-2-3 in a row (the third is the woods), 4-5 with one fog, 6 a house.
    fogs = { 1 => "Cloud", 2 => "Cloud", 3 => "trees", 4 => "Cloud", 5 => "Cloud", 6 => "" }
    links = []
    [[1, 2], [2, 3], [4, 5]].each { |a, b| [a, b].each { |m| (links[m] ||= []) << [a, 0, 0, b, 0, 9] } }
    read, gone, loads = [], [], []
    picture = Class.new { define_method(:initialize) { |file| read << @file = file }; define_method(:dispose) { gone << @file }; def bitmap; @file; end; attr_accessor :lost; alias_method :disposed?, :lost }
    cache = {}
    rpg = Module.new { const_set(:Cache, Module.new { define_singleton_method(:setKey) { |key, value| cache[key] = value } }) }
    set, tilesets = ->(name, value) { Object.const_set(name, value) }, $data_tilesets
    set.(:AnimatedBitmap, picture)
    had = Object.const_defined?(:RPG, false) ? Object.send(:remove_const, :RPG) : nil
    set.(:RPG, rpg)
    set.(:MapFactoryHelper, Module.new { define_singleton_method(:getMapConnections) { links } })
    $data_tilesets = fogs.transform_values { |fog| Struct.new(:fog_name).new(fog) }
    mod.define_singleton_method(:load_data) { |file| loads << file; Struct.new(:tileset_id).new(file[/\d+/].to_i) }
    trees, cloud = "Graphics/Fogs/trees", "Graphics/Fogs/Cloud"
    mod.fogs(1)
    assert_equal [cloud, trees], read
    mod.fogs(3)
    assert_equal [2, 3], [read.size, loads.size]
    cache.clear # as the game does on changing map
    mod.fogs(3)
    assert_equal({ cloud => cloud, trees => trees }, cache)
    assert_equal 2, read.size
    mod.fogs(6) # a house: let go
    assert_equal [cloud, trees], gone.sort_by(&:downcase)
    mod.fogs(4) # one fog alone is not kept
    assert_equal 2, read.size
    mod.fogs(2)
    assert_equal 4, read.size
    mod.instance_variable_get(:@fogs).each_value { |p| p.lost = true }
    mod.fogs(2)
    assert_equal 6, read.size
    links.clear
    mod.instance_variable_set(:@fogs_around, nil)
    mod.define_singleton_method(:load_data) { |_| raise "no file" }
    links[1] = [[1, 0, 0, 2, 0, 9]]
    mod.fogs(1) # goes on as the game did
  ensure
    $data_tilesets = tilesets
    Object.send(:remove_const, :RPG) if Object.const_defined?(:RPG, false)
    Object.const_set(:RPG, had) if had
    %i[AnimatedBitmap MapFactoryHelper].each { |c| Object.send(:remove_const, c) if Object.const_defined?(c, false) }
    mod.singleton_class.send(:remove_method, :load_data) if mod.singleton_methods(false).include?(:load_data)
    %i[@fogs @fogs_around].each { |v| mod.instance_variable_set(v, nil) }
  end

  def test_flameice_keys
    table = Class.new(Hash)
    table.class_eval(flame_ice("keys", :KEYS).("  def has_key?(*args)\n    for key in args\n      return false if !self.keys.include?(key)\n    end\n    return true\n  end\n"))
    t = table.new.merge!(:a => nil, "b" => 1)
    def t.keys = raise("all listed")
    assert_equal [true, true, true, false, false], [t.has_key?(:a), t.has_key?("b"), t.has_key?(:a, "b"), t.has_key?(:c), t.has_key?(:a, :c)]
  end

  # The question asks for its translation with the name and the types apart.
  def test_flameice_starter
    code = <<~'RUBY'
      a = _INTL("<ac>Vuoi scegliere #{@pkmnname}, <br>il Pokèmon #{type1}/#{type2} ?</ac>")
      b = _INTL("<ac>Would you like to choose #{@pkmnname}, <br>the #{type1} type Pokèmon?</ac>")
      c = _INTL("<ac>Would you like to choose #{@pkmnname}, <br>the #{type1} type Pokèmon?</ac>")
      ["YES",388]
      ["YES",442]
    RUBY
    ask = "RetrodexFlameIce.starter(@pokemon)"
    assert_equal "a = #{ask}\nb = #{ask}\nc = #{ask}\n[_INTL(\"YES\"),388]\n[_INTL(\"YES\"),442]\n", flame_ice("starter", :STARTER).(code)
  end

  def test_flameice_menu_words
    code = "  def self.name(ref)\n    return @@menuEntry[ref][0]\n  end\n"
    menu = Module.new { def self._INTL(s) = "it:#{s}" }
    menu.module_eval("@@menuEntry = { bag: ['Bag'], player: ['\\\\PN'] }\n" + flame_ice("menu", :WORDS).(code))
    assert_equal "it:Bag", menu.name(:bag)
    # The player's name is written on a copy: another save has its own.
    menu.name(:player).gsub!("\\PN", "Red")
    assert_equal "\\PN", menu.name(:player)
  end

  def test_flameice_italian
    mod = RetrodexFlameIce
    messages = Module.new { def self.getFromHash(_type, key) = key == "Party" ? "Festa" : key }
    messages.singleton_class.prepend(mod::Texts)
    mod.stub(:italian?, false) { assert_equal "Continue", messages.getFromHash(24, "Continue") }
    mod.stub(:italian?, true) do
      assert_equal ["Continua", "Festa", "Not known"], ["Continue", "Party", "Not known"].map { |k| messages.getFromHash(24, k) }
      # The sound's own name again, in the translated text.
      assert_equal "\\se[]{1} ha imparato {2}!\\se[Pkmn move learnt]",
                   mod.italian("\\se[]{1} learned {2}!\\se[Pkmn move learnt]", "\\se[]{1} ha imparato {2}!\\se[Pkmn mossa appresa]")
      assert_nil mod.italian(nil, nil)
    end
    marks = ->(s) { s.scan(/\{\d\}|<[^>]*>|\\\w+\[/).sort }
    mod::ITALIAN.each { |key, text| assert_equal marks.(key), marks.(text), key }
  end

  def test_flameice_tiles
    table = Class.new do
      attr_reader :cells
      def initialize(w, h, d) = (@w, @h, @d, @cells = w, h, d, Hash.new(0))
      def xsize = @w
      def ysize = @h
      def zsize = @d
      def [](*at) = @cells[at]
      def []=(x, y, z, v) @cells[[x, y, z]] = v end
    end
    data = table.new(2, 2, 3)
    data[0, 0, 0] = 48
    data[1, 0, 1] = 663
    data[1, 1, 2] = 1158
    map = Struct.new(:tileset_id, :data).new(1, data)
    tilesets = [nil, Struct.new(:passages).new(table.new(664, 1, 1))]
    assert_equal 1, RetrodexFlameIce.fix_tiles(map, tilesets)
    assert_equal [48, 663, 0], [data[0, 0, 0], data[1, 0, 1], data[1, 1, 2]]
    assert_equal 0, RetrodexFlameIce.fix_tiles(map, nil)
  end

  # Only Ice, and only from the author's test house.
  def test_flameice_start
    system = Struct.new(:start_map_id, :start_x, :start_y)
    start = lambda do |title, map|
      s = system.new(map, 1, 2)
      RetrodexControls.stub(:game_title, title) { RetrodexFlameIce.fix_start(s) }
      s.to_a
    end
    assert_equal [351, 9, 7], start.("Pokemon Ice v2.5", 536)
    assert_equal [351, 1, 2], start.("Pokemon Ice v2.6", 351)
    assert_equal [536, 1, 2], start.("Pokemon Flame v2.5", 536)
  end

  # A crossing that cannot be drawn does not stop the event.
  def test_flameice_ferry
    events = Class.new { include RetrodexFlameIce::Compat }.new
    seen = []
    old, $game_map = $game_map, Struct.new(:map_id).new(412)
    RetrodexFlameIce::Ferry.stub(:run, ->(back) { seen << back }) { events.send(:seaGallop) }
    $game_map = Struct.new(:map_id).new(411)
    RetrodexFlameIce::Ferry.stub(:run, ->(back) { seen << back }) { events.send(:seaGallop) }
    assert_equal [true, false], seen
    RetrodexFlameIce::Ferry.stub(:run, ->(_) { raise "no picture" }) { events.send(:seaGallop) }
  ensure
    $game_map = old
  end

  def test_flameice_buttons_and_texts
    pad = Class.new { attr_accessor :down; %i[trigger? press? repeat? release?].each { |m| define_method(m) { |b| b == down } } }
    pad.prepend(RetrodexFlameIce::Buttons)
    pad = pad.new
    at = ->(key, ask) { pad.down = key; [pad.trigger?(ask), pad.press?(ask)] }
    assert_equal [true, true], at.(Input::L, Input::X)
    assert_equal [true, true], at.(Input::R, Input::Y)
    assert_equal [true, true], at.(Input::X, Input::X)
    assert_equal [false, false], at.(Input::C, Input::X)
    row = ->(s) { RetrodexKeyTexts::GAMES["RetrodexFlameIce"].inject(s) { |x, (re, to)| x.gsub(re, to) } }
    assert_equal "(premi B per uscire)", row.("(premi esc per uscire)")
    assert_equal "Press B to exit", row.("Press ESC to exit")
    assert_equal "Prescription", row.("Prescription")
    # The engine puts every game's rule in one pattern: each must be allowed there.
    Regexp.union(*RetrodexKeyTexts::GAMES["RetrodexFlameIce"].map(&:first))
    assert_equal %w[en es fr it], RetrodexFlameIce::ROWS.keys.sort
    assert_equal [8], RetrodexFlameIce::ROWS.values.map(&:length).uniq
    refute RetrodexFlameIce.game?
    ["Pokemon Flame v2.5", "Pokemon Ice v2.5"].each { |t| RetrodexControls.stub(:game_title, t) { assert RetrodexFlameIce.game? } }
    RetrodexControls.stub(:game_title, "Pokemon Icefield") { refute RetrodexFlameIce.game? }
  end

  def test_flameice_options
    lines = "[\n       EnumOption.new(_INTL(\"Text Entry\"),[_INTL(\"Cursor\"),_INTL(\"Keyboard\")],\n         proc { $PokemonSystem.textinput },\n" \
            "         proc { |value| $PokemonSystem.textinput = value }\n       ),\n       EnumOption.new(_INTL(\"Screen Size\"),[_INTL(\"S\")],\n" \
            "         proc { 1 },\n         proc { |value|\n           if $PokemonSystem.screensize != value\n             $PokemonSystem.screensize = value\n" \
            "             pbSetResizeFactor($PokemonSystem.screensize)\n           end\n         }\n       )\n]\n"
    host = Module.new { def self._INTL(s) = s }
    host.const_set(:EnumOption, Struct.new(:name, :values, :get, :set))
    [[true, ["Text Entry"]], [false, []]].each do |keyboard, names|
      RetrodexControls.stub(:keyboard?, keyboard) do
        assert_equal names, host.module_eval(flame_ice("options", :OPTIONS).(lines)).map(&:name)
      end
    end
  end

  # The gym leader renamed only in the dialogues has the battle of the old name.
  def test_perseida_leader
    base = Class.new { def pbLoadTrainer(type, name, id = 0) name == "Belenus" ? [Struct.new(:name).new("Belenus"), [], [type, id]] : nil end }
    base.prepend(RetrodexPerseida::Trainers)
    found = base.new.pbLoadTrainer(157, "Ignatius", 1)
    assert_equal "Ignatius", found[0].name
    assert_equal [157, 1], found[2]
    assert_nil base.new.pbLoadTrainer(3, "Nobody")
    assert_equal "Belenus", base.new.pbLoadTrainer(157, "Belenus")[0].name
  end

  def test_perseida_events_and_texts
    cmd = Struct.new(:code, :parameters)
    list = [cmd.new(355, ["$PokemonBag.pbDeleteItem(:GRANBAYA)"]), cmd.new(355, ["$PokemonBag.pbDeleteItem(:POTION)"]), cmd.new(0, [])]
    page = Struct.new(:list).new(list)
    RetrodexPerseida.fix_map(Struct.new(:events).new({ 1 => Struct.new(:pages).new([page]) }))
    assert_equal ["$PokemonBag.pbDeleteItem(:POTION)", nil], list.map { |c| c.parameters[0] }
    assert_equal %w[en es fr it], RetrodexPerseida::ROWS.keys.sort
    assert_equal [8], RetrodexPerseida::ROWS.values.map(&:length).uniq
    refute RetrodexPerseida.game?
    RetrodexControls.stub(:game_title, "Pokemon Perseida") { assert RetrodexPerseida.game? }
    row = ->(s) { RetrodexKeyTexts::GAMES['RetrodexPerseida'].inject(s) { |x, (re, to)| x.gsub(re, to) } }
    assert_equal "podr\u00e1s usarla pulsando el bot\u00f3n X.</ac>", row.("podr\u00e1s usarla pulsando la tecla Z.</ac>")
    assert_equal "solo debes pulsar el bot\u00f3n X.", row.("solo debes pulsar la tecla Z.")
    assert_equal "(usa la tecla Z) para completarlo", row.("(usa la tecla Z) para completarlo")
  end

  # Pokemon Reminiscencia V2.3 (Essentials BES-T, scripts in Data/export).
  def test_reminiscencia_buttons
    apply = ->(code, name) { RetrodexSource.apply(code, RetrodexReminiscencia::FILES[name][1], "test") }
    map = "    if Input.trigger?(Input::B)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled\n" \
          "    if Input.trigger?(Input::A)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem\n" \
          "    if Input.trigger?(Input::F5)\n"
    out = apply.(map, '0530 Scene_Map')
    assert_includes out, "    if Input.trigger?(Input::A)\n      unless pbMapInterpreterRunning?"
    assert_includes out, "    if Input.trigger?(Input::B)\n      if !pbMapInterpreterRunning?"
    assert_includes out, "if (Input.trigger?(Input::F5) || Input.trigger?(Input::X))"
    page = "if Input.triggerex?(0x53)\nif Input.triggerex?(0x41)\n"
    assert_equal "if Input.triggerex?(0x53) || Input.trigger?(Input::R)\nif Input.triggerex?(0x41) || Input.trigger?(Input::L)\n",
                 apply.(page, '2473 Dating Sim Task Screen')
    menu = "if Input.triggerex?(0x54)\nif Input.triggerex?(0x53)\n"
    assert_equal "if Input.triggerex?(0x54) || RetrodexReminiscencia.use_l?\nif Input.triggerex?(0x53) || Input.trigger?(Input::A)\n",
                 apply.(menu, '2150 Menu Pausa_NEW')
    assert_equal "def showControles\n    return RetrodexKeysPage.show(true)\n", apply.("def showControles\n", '2172 Pantalla Final y Controles')
  end

  # Its scripts are in Data/export, not in a folder called Scripts.
  def test_reminiscencia_scripts_folder
    before = RetrodexSource.files.dup
    RetrodexSource.files["0530 scene_map.rb"] = [:changes]
    assert_equal [:changes], RetrodexSource.for_path("Data/export/0530 Scene_Map.rb")
    assert_nil RetrodexSource.for_path("export/Data/0530 Scene_Map.rb")
    assert_nil RetrodexSource.for_path("Data/0530 Scene_Map.rb")
  ensure
    RetrodexSource.files.replace(before)
  end

  # The battle's pictures are drawn on one bitmap of their own, only when the
  # animation goes on (or every 12 times).
  def test_reminiscencia_battle_pictures
    code = "      self.bitmap=@isSubstitute ? @substitute.bitmap.clone : @_iconbitmap.bitmap.clone\n" \
           "      @shadow.bitmap=@isSubstitute ? @substitute.bitmap.clone : @_iconbitmap.bitmap.clone\n      @shadow.skew(70)\n"
    out = RetrodexSource.apply(code, RetrodexReminiscencia::BUGS['1190 Pokemon_Sprites'], "test")
    refute_match(/clone|skew/, out)
    source = Struct.new(:bitmap, :currentIndex).new(Object.new, 0)
    sprite = Object.new
    drawn = Array.new(13) { RetrodexReminiscencia.redraw?(sprite, source) }
    assert_equal [true] + [false] * 11 + [true], drawn
    source.currentIndex = 1
    assert RetrodexReminiscencia.redraw?(sprite, source)
    refute RetrodexReminiscencia.redraw?(sprite, source)
  end

  def test_reminiscencia_errors
    fix = ->(code, name) { RetrodexSource.apply(code, RetrodexReminiscencia::BUGS[name], "test") }
    assert_equal "showanimation=true,dancercheck=false)\n    originalTarget=target\n    realnumhits=0\n",
                 fix.("showanimation=true,dancercheck=false)\n    realnumhits=0\n", '0760 PokeBattle_Battler')
    assert_equal "thispkmn.pbThis)\n!pbIsOpposing?(idxPokemon)", fix.("thispkmn.pbThis,movename)\n!pbIsOpposing?(idsPokemon)", '0800 PokeBattle_Battle')
  end

  def test_reminiscencia_texts_and_name
    assert_equal %w[en es fr it], RetrodexReminiscencia::ROWS.keys.sort
    assert_equal [8], RetrodexReminiscencia::ROWS.values.map(&:length).uniq
    refute RetrodexReminiscencia.game?
    RetrodexControls.stub(:game_title, "Pok\u00e9mon Reminiscencia") { assert RetrodexReminiscencia.game? }
    RetrodexControls.stub(:game_title, "Reminiscencia") { assert RetrodexReminiscencia.game? }
    row = ->(s) { RetrodexKeyTexts::GAMES['RetrodexReminiscencia'].inject(s) { |x, (re, to)| x.gsub(re, to) } }
    assert_equal "Pulsa A para confirmar.", row.("Pulsa ENTER para confirmar.")
    assert_equal "Press A to confirm.", row.("Press ENTER to confirm.")
    assert_equal "Pulsa X para seleccionar el m\u00e1ximo", row.("Pulsa Z para seleccionar el m\u00e1ximo")
    assert_equal "CONSTRUIR -> A", row.("CONSTRUIR -> C")
  end

  # Pokemon GS Vitro 2.0.3 (Essentials BES-T, Data/Scripts.rxdata, Ruby 1.8).
  def test_gsvitro_map_and_run
    map = "    if Input.trigger?(Input::B)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled or $game_player.moving?\n        $game_temp.menu_calling = true\n" \
          "    if Input.trigger?(Input::A)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem && $PokemonSystem.runstyle==1\n"
    out = RetrodexSource.apply(map, RetrodexGSVitro::SCENE_MAP, "test")
    assert_includes out, "    if Input.trigger?(Input::A)\n      unless pbMapInterpreterRunning?"
    assert_includes out, "    if false\n      if !pbMapInterpreterRunning?"
    run = "    input=($PokemonSystem.runstyle==1) ? ($PokemonGlobal && $PokemonGlobal.runtoggle) : Input.press?(Input::A)\n"
    assert_equal "    input=Input.press?(Input::B)\n", RetrodexSource.apply(run, RetrodexGSVitro::WALK_RUN, "test")
    mixed = "    input = ($PokemonGlobal && $PokemonGlobal.runtoggle) || Input.press?(Input::A)\n      if Input.press?(Input::A)\n        @besmix_aframes += 1\n"
    out = RetrodexSource.apply(mixed, RetrodexGSVitro::MIXED_RUN, "test")
    refute_includes out, "Input::A"
  end

  def test_gsvitro_menus_and_options
    keys = "  ITEMKEYS      = [Input::F5,Input::F4,Input::F3]\n  ITEMKEYSNAMES = [_INTL(\"F5\"),_INTL(\"F4\"),_INTL(\"F3\")]\n"
    out = RetrodexSource.apply(keys, RetrodexGSVitro::CONTROLS, "test")
    assert_includes out, "ITEMKEYSNAMES = RetrodexGSVitro::ITEM_BUTTONS"
    refute_includes out, "F3"
    opts = "  \"parameters\"  => [_INTL(\"Mantener\"), _INTL(\"Alternar\"), _INTL(\"Mixto\")],\n" \
           "  \"condition\"   => proc { next !$joiplay && !$kirin},\n  \"condition\"   => proc { next $MKXP },\n"
    out = RetrodexSource.apply(opts, RetrodexGSVitro::OPTIONS, "test")
    assert_equal 3, out.scan("proc { next false }").length
    entry = "  if $PokemonSystem.keyboardEntry == 0 #USEKEYBOARDTEXTENTRY\n"
    assert_equal "  if RetrodexControls.keyboard? && $PokemonSystem.keyboardEntry == 0\n", RetrodexSource.apply(entry, RetrodexGSVitro::TEXT_ENTRY, "test")
    page = "  PAGES = 2\n  def drawPage(id=0)\n    @overlay.clear\n"
    assert_includes RetrodexSource.apply(page, RetrodexGSVitro::CONTROLS_PAGE, "test"), "return RetrodexGSVitro.draw_controls(@overlay)"
    close = "      if Input.trigger?(Input::B)\n        break\n"
    assert_includes RetrodexSource.apply(close, RetrodexGSVitro::CONTROLS_CLOSE, "test"), "Input.trigger?(Input::C)"
    msg = "def Kernel.pbMessageDisplay(msgwindow,message,letterbyletter=true,commandProc=nil)\n  return if !msgwindow\n"
    assert_includes RetrodexSource.apply(msg, RetrodexGSVitro::MESSAGES, "test"), "message = RetrodexGSVitro.fix_text(message)"
    field = "def pbUseKeyItem(itemKeyNumber)\n"
    assert_includes RetrodexSource.apply(field, RetrodexGSVitro::FIELD, "test"), "RetrodexGSVitro.say(:empty_slot)"
  end

  # Room PC > Items (GS Vitro, same code in Opalo): pbShowCommandsWithHelp(nil, ...)
  # left $game_temp.message_window_showing on (only A worked afterwards).
  def test_essentials_commands_with_help_turn_message_flag_off
    src = "module Kernel\n  def self.pbCreateMessageWindow; $game_temp.message_window_showing = true; Class.new { def dispose; end }.new; end\n" \
          "  def self.pbDisposeMessageWindow(w); $game_temp.message_window_showing = false; end\nend\n" \
          "def Kernel.pbShowCommandsWithHelp(msgwindow,commands,help,cmdIfCancel=0,defaultCmd=0)\n" \
          "  msgwin=msgwindow\n  if !msgwindow\n    msgwin=Kernel.pbCreateMessageWindow\n  end\n  ret=1\n" \
          "  if !msgwindow\n    msgwin.dispose\n  end\n  return ret\nend\n\ndef other\n  msgwin.dispose\nend\n"
    out = RetrodexEssentialsFixes.fix_commands_with_help(src)
    assert_equal 1, out.scan("Kernel.pbDisposeMessageWindow(msgwin)").length
    assert_includes out, "def other\n  msgwin.dispose", "other methods untouched"
    $game_temp = Struct.new(:message_window_showing).new(false)
    eval(out, TOPLEVEL_BINDING)
    assert_equal 1, Kernel.pbShowCommandsWithHelp(nil, [], [])
    assert_equal false, $game_temp.message_window_showing
    assert_nil RetrodexEssentialsFixes.fix_commands_with_help(out), "already fixed"
    assert_nil RetrodexEssentialsFixes.fix_commands_with_help("def Kernel.pbShowCommandsWithHelp(a)\n  msgwin.dispose\nend\n"), "no pbDisposeMessageWindow here"
  ensure
    $game_temp = nil
  end

  # Keys the phone lacks, in code shared by every Essentials game.
  def test_essentials_text_entry_confirm_and_cancel
    src = "def pbFreeText(msgwindow,currenttext,passwordbox,maxlength,width=240)\n" \
          "  loop do\n    if Input.triggerex?(0x1B)\n      ret=currenttext\n      break\n" \
          "    elsif Input.triggerex?(13)\n      ret=window.text\n      break\n    end\n  end\nend\n" \
          "class PokemonEntryScene\n  def pbEntry1\n    if Input.triggerex?(:ESCAPE) && @minlength==0\n      x\n" \
          "    elsif Input.triggerex?(:RETURN) && @sprites[\"entry\"].text.length>=@minlength\n      y\n    end\n  end\n" \
          "  def pbEntry2\n    if Input.triggerex?(:ESCAPE)\n    end\n  end\nend\n"
    out = RetrodexEssentialsFixes.fix_text_entry(src)
    assert_includes out, "if (Input.triggerex?(0x1B) || RetrodexControls.cancel_text?)\n"
    assert_includes out, "elsif (Input.triggerex?(13) || RetrodexControls.confirm_text?)\n"
    assert_includes out, "if (Input.triggerex?(:ESCAPE) || RetrodexControls.cancel_text?) && @minlength==0"
    assert_includes out, "elsif (Input.triggerex?(:RETURN) || RetrodexControls.confirm_text?) && @sprites"
    assert_includes out, "def pbEntry2\n    if Input.triggerex?(:ESCAPE)\n", "other methods untouched"
    assert_nil RetrodexEssentialsFixes.fix_text_entry(out), "already fixed"
    RubyVM::InstructionSequence.compile(out)
  end

  # A key a game patch already pairs is left; the other one is added
  # (Unbreakable Ties: its patch only confirmed with A, B did not cancel).
  def test_essentials_text_entry_left_to_game_patch
    src = "def pbFreeText(a)\n  if Input.triggerex?(0x1B) || RetrodexControls.cancel_text?\n  end\n  if Input.triggerex?(13)\n  end\nend\n"
    assert_equal "def pbFreeText(a)\n  if Input.triggerex?(0x1B) || RetrodexControls.cancel_text?\n  end\n  if (Input.triggerex?(13) || RetrodexControls.confirm_text?)\n  end\nend\n",
                 RetrodexEssentialsFixes.fix_text_entry(src)
    ut = "  def pbEntry1\n      if Input.triggerex?(:ESCAPE) && @minlength==0\n        x\n" \
         "      elsif (Input.triggerex?(:RETURN) || RetrodexControls.confirm_text?) && @sprites[\"entry\"].text.length>=@minlength\n  end\n"
    out = RetrodexEssentialsFixes.fix_text_entry(ut)
    assert_includes out, "if (Input.triggerex?(:ESCAPE) || RetrodexControls.cancel_text?) && @minlength==0"
    assert_equal 1, out.scan("confirm_text?").length
    assert_nil RetrodexEssentialsFixes.fix_text_entry(out), "already fixed"
    reborn = "def pbFreeText(a)\n  Input.triggerex?(Input::KEY_RETURN) || RetrodexReborn.confirm_text?\nend\n"
    assert_nil RetrodexEssentialsFixes.fix_text_entry(reborn)
  end

  def test_unbreakable_ties_jumpdown_on_l_and_r_in_plugins
    raw = Module.new do
      def self.down; @down ||= []; end
      def self.trigger?(b, *r) down.include?(b) end
    end
    raw.singleton_class.prepend(RetrodexUT::Buttons)
    raw.down.replace([Input::L])
    assert raw.trigger?(Input::Y), "L = JUMPDOWN"
    raw.down.replace([Input::R])
    assert raw.trigger?(Input::Z), "R = SPECIAL (swap)"
    refute raw.trigger?(Input::Y)
    evs = "        elsif Input.trigger?(Input::R)\n          max_addable = 1\n"
    assert_includes RetrodexSource.apply(evs, RetrodexUT::EVS, "t"), "Input.trigger?(Input::R) || Input.trigger?(Input::SPECIAL)"
    gacha = "      if Input.trigger?(Input::R)\r\n        changeBanner(0)\r\n"
    assert_includes RetrodexSource.apply(gacha, RetrodexUT::GACHA, "t"), "Input.trigger?(Input::R) || Input.trigger?(Input::SPECIAL)\r\n"
  end

  def test_essentials_fixes_on_plugins
    require 'zlib'
    title = "    if Input.press?(Input::DOWN) && Input.press?(Input::B) && Input.press?(Input::CTRL)\n"
    data = [["Modular Title Screen", {}, [["Scene Intro.rb", Zlib::Deflate.deflate(title)]]]]
    RetrodexEssentialsFixes.fix_plugins(data)
    assert_includes Zlib::Inflate.inflate(data[0][2][0][1]), "(Input.press?(Input::CTRL) || Input.press?(Input::L))"
  end

  def test_essentials_voltorb_notes_and_delete_combo
    v = "class VoltorbFlip\n  def pbUpdate\n    if Input.trigger?(Input::CTRL)\n      memo\n    end\n  end\nend\n"
    out = RetrodexEssentialsFixes.fix_voltorb(v)
    assert_includes out, "if (Input.trigger?(Input::CTRL) || Input.trigger?(Input::A))\n"
    assert_nil RetrodexEssentialsFixes.fix_voltorb(v.sub("memo", "Input.trigger?(Input::A)")), "Input::A already used"
    assert_nil RetrodexEssentialsFixes.fix_voltorb("if Input.trigger?(Input::CTRL)\nend\n"), "not Voltorb Flip"
    t = "    if Input.press?(Input::DOWN) &&\r\n       Input.press?(Input::B) &&\r\n       Input.press?(Input::CTRL)\r\n      delete\r\n    end\r\n"
    out = RetrodexEssentialsFixes.fix_delete_combo(t)
    assert_includes out, "Input.press?(Input::B) &&\r\n       (Input.press?(Input::CTRL) || Input.press?(Input::L))\r\n"
    assert_nil RetrodexEssentialsFixes.fix_delete_combo("if Input.press?(Input::CTRL)\nend\n")
    assert_equal out, RetrodexEssentialsFixes.fix_script(t, "test")
  end

  def test_reborn_field_notes_pulse_dex_and_bag_move
    menu = "        cw.index += 2\n        tts(texts[cw.index + 1])\n        update_menu = true\n" \
           "      elsif Input.trigger?(Input::Y) && canCheckFieldApp?(fieldnotes)\n        pbPlayCursorSE()\n" \
           "        infoscene = Scene_FieldNotes_Battle.new\n        pbCheckPokegearScene(infoscene, fieldnotes)\n" \
           "        update_menu = true\n      elsif Input.trigger?(Input::Z) && canCheckPulseDex?(pulsenotes)\n"
    moves = "        ttsMove(battler, cw.index, cw.zButton == 2)\n        update_menu = true\n" \
            "      elsif Input.trigger?(Input::DOWN) && (cw.index & 2) == 0\n" \
            "        ttsMove(battler, cw.index, cw.zButton == 2)\n        update_menu = true\n" \
            "      elsif Input.trigger?(Input::Y) && canCheckFieldApp?(fieldnotes)\n"
    out = RetrodexSource.apply(RetrodexSource.apply(menu + moves, RetrodexReborn::BATTLE_MENU, "t"), RetrodexReborn::BATTLE_MOVES, "t")
    assert_equal 2, out.scan("(Input.trigger?(Input::Y) || Input.trigger?(Input::A)) && canCheckFieldApp?").length
    assert_includes out, "(Input.trigger?(Input::Z) || Input.trigger?(Input::X)) && canCheckPulseDex?"
    insp = "        if Input.trigger?(Input::Y) && canCheckFieldApp?(fieldnotes)\n          x\n" \
           "        elsif Input.trigger?(Input::Z) && canCheckPulseDex?(pulsenotes)\n"
    assert RetrodexSource.apply(insp.gsub(/^        if/, "          if"), RetrodexReborn::BATTLE_INSPECT, "t")
    # Reborn Bag.rb order: pbWithdrawItemScreen (1068), Bag switching, the
    # Bag's menu (Cancel 1182, pbShowCommands 1185).
    show = "      command = @scene.pbShowCommands(_INTL(\"{1} is selected.\", itemname), commands)\r\n"
    bag = show + "        # Select item for switching if A is pressed\r\n        if Input.trigger?(Input::Y)\r\n" \
          "      commands[commands.length] = _INTL(\"Cancel\")\r\n      # Show commands generated above\r\n" \
          "      itemname = x\r\n" + show
    out = RetrodexSource.apply(bag, RetrodexReborn::BAG_MOVE, "t")
    assert_equal 2, out.scan("if defined?(cmdRetrodexMove) && command == cmdRetrodexMove").length, "Withdraw and the Bag's menu"
    assert_includes out, "if Input.trigger?(Input::Y) || RetrodexReborn.take_move(self)\r\n"
    assert_includes out, "commands[cmdRetrodexMove] = RetrodexControls.pick(RetrodexReborn::MOVE_TEXT)\r\n      commands[commands.length] = _INTL(\"Cancel\")"
    scene = Object.new
    assert_equal false, RetrodexReborn.take_move(scene)
    scene.instance_variable_set(:@retrodex_move, true)
    assert_equal true, RetrodexReborn.take_move(scene)
    assert_equal false, RetrodexReborn.take_move(scene), "only once"
    # PC > Item Storage > Withdraw has the same pbShowCommands line, with no
    # "Move" entry: the added check must not raise a NameError there.
    withdraw = "def retrodex_withdraw(itemname, commands)\n" +
      RetrodexSource.apply("      command = @scene.pbShowCommands(_INTL(\"{1} is selected.\", itemname), commands)\n",
                           [RetrodexReborn::BAG_MOVE[2]], "t").sub(" # Retrodex", "") + "command\nend\n"
    m = Module.new
    m.module_eval("def _INTL(*a) a.join end\n" + withdraw)
    obj = Object.new.extend(m)
    obj.instance_variable_set(:@scene, Struct.new(:x) { def pbShowCommands(*) 2 end }.new)
    assert_equal 2, obj.retrodex_withdraw("Potion", [])
  end

  def test_fire_ash_raid_database_and_universe_map_plugins
    raid = "      elsif Input.trigger?(Input::JUMPDOWN)\n        if @raidlist.length>1 && pkmn!=@raidlist.last\n"
    assert_includes RetrodexSource.apply(raid, RetrodexFireAsh::RAID_DB, "t"), "Input.trigger?(Input::JUMPDOWN) || Input.trigger?(Input::L)"
    map = "      if Input.press?(Input::CTRL)\r\n        if Input.trigger?(Input::UP)\r\n          @sprites['principal'].zoom_x += 0.1\r\n"
    require 'zlib'
    data = [["Universe", {}, [["a.rb", Zlib::Deflate.deflate(map)]]], ["Other", {}, [["b.rb", Zlib::Deflate.deflate("x = 1\n")]]]]
    RetrodexSource.patch_plugins(data, RetrodexEssentialsFixes::PLUGINS)
    assert_includes Zlib::Inflate.inflate(data[0][2][0][1]), "if Input.press?(Input::CTRL) || Input.press?(Input::R)\r\n"
    assert_equal "x = 1\n", Zlib::Inflate.inflate(data[1][2][0][1])
  end

  def test_pokemon_z_bag_search_text
    src = "ESCAPE = 0x1B\nRETURN = 13\n\ndef handle_input(window, msg_window, current_text = '')\n  Graphics.update\n" \
          "  if Input.triggerex?(ESCAPE)\n    window.text = current_text\n    return true\n  elsif Input.triggerex?(RETURN)\n    return true\n  end\nend\n"
    out = RetrodexEssentialsFixes.fix_text_entry(src)
    assert_includes out, "if (Input.triggerex?(ESCAPE) || RetrodexControls.cancel_text?)\n"
    assert_includes out, "elsif (Input.triggerex?(RETURN) || RetrodexControls.confirm_text?)\n"
  end

  def test_opalo_f5_on_select_and_r_on_phone_r
    eval(SRC[/^module RetrodexOpalo\n.*?^end\n/m], TOPLEVEL_BINDING) unless defined?(::RetrodexOpalo)
    Input.const_set(:F5, 40)
    Input.const_set(:W, 41)
    assert_equal Input::X, ::RetrodexOpalo.phone_button(Input::F5)
    assert_equal Input::W, ::RetrodexOpalo.phone_button(Input::R)
    assert_nil ::RetrodexOpalo.phone_button(Input::C)
    assert_equal 8, RetrodexControls.pick(::RetrodexOpalo::ROWS).length
  ensure
    Input.send(:remove_const, :F5) if Input.const_defined?(:F5, false)
    Input.send(:remove_const, :W) if Input.const_defined?(:W, false)
  end

  def test_gs_vitro_mail_text
    src = "def Kernel.pbFreeText(msgwindow,currenttext,passwordbox,maxlength,width=240)\n  loop do\n    events=KeyboardText.poll\n" \
          "    if events.any?{|e| e[0]==KeyboardText::VK_ESCAPE}\n      ret=currenttext\n      break\n    end\n" \
          "    if events.any?{|e| e[0]==KeyboardText::VK_RETURN}\n      ret=window.text\n      break\n    end\n  end\nend\n"
    out = RetrodexEssentialsFixes.fix_text_entry(src)
    assert_includes out, "if (events.any?{|e| e[0]==KeyboardText::VK_ESCAPE} || RetrodexControls.cancel_text?)\n"
    assert_includes out, "if (events.any?{|e| e[0]==KeyboardText::VK_RETURN} || RetrodexControls.confirm_text?)\n"
    RubyVM::InstructionSequence.compile(out)
  end

  def test_tgom_mail_text_and_rankup_delete_combo
    src = "def pbFreeText(msgwindow,currenttext,passwordbox,maxlength,width=240)\n" \
          "    if Input.trigger?(Input::ESC)\n      ret=currenttext\n    elsif Input.trigger?(Input::ENTER)\n      ret=window.text\n    end\nend\n"
    out = RetrodexEssentialsFixes.fix_text_entry(src)
    assert_includes out, "if (Input.trigger?(Input::ESC) || RetrodexControls.cancel_text?)\n"
    assert_includes out, "elsif (Input.trigger?(Input::ENTER) || RetrodexControls.confirm_text?)\n"
    combo = "if Input.press?(Input::DOWN) && Input.press?(Input::BACK) && Input.press?(Input::CTRL)\n"
    assert_includes RetrodexEssentialsFixes.fix_delete_combo(combo), "Input.press?(Input::BACK) && (Input.press?(Input::CTRL) || Input.press?(Input::L))"
  end

  def test_key_texts_typed_help_and_games
    f = ->(t) { RetrodexKeyTexts.fix(t) }
    assert_equal "Enter text using the keyboard. Press\nB to cancel, or A to confirm.", f.("Enter text using the keyboard. Press\nESC to cancel, or ENTER to confirm.")
    assert_equal "Enter text using the keyboard. Press\nA to confirm, or B to cancel.", f.("Enter text using the keyboard. Press\nEnter to confirm, or Esc to cancel.")
    assert_equal "Inserisci il testo usando la tastiera. Premi\nA per confermare, o B per annullare.", f.("Inserisci il testo usando la tastiera. Premi\nInvio per confermare, o Esc per annullare.")
    assert_equal "Escribe texto usando el teclado.\nPulsa A para confirmar.", f.("Escribe texto usando el teclado.\nPulsa ENTER para confirmar.")
    assert_equal "Press ENTER to start", f.("Press ENTER to start"), "only typing help"
    assert_equal "Place your wager with the arrows, then press A.", f.("Place your wager with the arrows, then press the C key.")
    RetrodexKeyTexts.instance_variable_set(:@any, nil)
    RetrodexKeyTexts.instance_variable_set(:@table, RetrodexKeyTexts::COMMON + RetrodexKeyTexts::GAMES.values.flatten(1))
    assert_equal "Presionar\nB para cancelar o A para confirmar. teclado", f.("Presionar\nESC para cancelar o INTRO para confirmar. teclado")
    assert_equal "\bFeeling slow? Press Y.", f.("\bFeeling slow? Press the 'F' or 'F7' key.")
    assert_equal "\\bTi senti lento? Premi Y.", f.("\\bTi senti lento? Premi il tasto 'F' o 'F7'.")
    assert_equal "\\bVuoi salvare pi\u00f9 in fretta? Premi L.", f.("\\bVuoi salvare pi\u00f9 in fretta? Premi il tasto 'Alt' sinistro.")
    assert_equal "Premi A per altri dettagli.", f.("Premi Invio per altri dettagli.")
    assert_equal "Vedi Passiva - Premi A.\n", f.("Vedi Passiva - Premi Usa/Interagisci.\n")
    assert_equal "Sempre che tu non chiuda il gioco perch\u00e9", f.("Sempre che tu non prema F12 perch\u00e9")
    assert_equal "Dr\u00fccke Y.", f.("Dr\u00fccke 'F' oder 'F7'."), "a translation we do not know"
    assert_equal "Se premi il tasto X puoi aprire il men\u00f9", RetrodexXeno.phone_keys("Se premi il tasto X puoi aprire il men\u00f9")
    assert_equal "Try pressing L or \nR in battle to inspect", f.("Try pressing Q or \nW in battle to inspect")
    assert_equal "Es f\u00e1cil, aprietas el \nbot\u00f3n A.", f.("Es f\u00e1cil, aprietas la \ntecla C.")
    mt = Module.new do
      def self.getFromHash(t, s) s end
      def self.getFromMapHash(m, s) s end
    end
    mt.singleton_class.prepend(RetrodexKeyTexts::Lookup)
    assert_equal "Pulsa L.", mt.getFromMapHash(1, "Pulsa la tecla 'Alt' izquierda.")
  ensure
    RetrodexKeyTexts.instance_variable_set(:@table, nil)
    RetrodexKeyTexts.instance_variable_set(:@any, nil)
  end

  # Pokemon Rejuvenation 14.0 (Scripts/*.rb and Scripts/Rejuv).
  def test_rejuv_map_keys
    src = "    # Pause Menu\n    if Input.trigger?(Input::B)\n      menu\n    end\n" \
          "    @smartTravel = false if Input.time?(Input::A) == 0.0 && !Input.release?(Input::A)\n    if Input.time?(Input::A) >= 0.5\n      fly\n" \
          "    elsif Input.release?(Input::A) && !Input.press?(Input::A)\n      if @smartTravel\n        fly\n      end\n    end\n" \
          "    @quickSave = false if Input.time?(Input::Z) == 0.0 && !Input.release?(Input::Z)\n    if Input.time?(Input::Z) >= 0.5\n      place\n" \
          "    elsif Input.release?(Input::Z) && !Input.press?(Input::Z)\n      if @quickSave || true\n        save\n      end\n    end\n" \
          "    @textLog = false if Input.time?(Input::Y) == 0.0 && !Input.release?(Input::Y)\n    if Input.time?(Input::Y) >= 0.5\n      log\n" \
          "    elsif Input.release?(Input::Y) && !Input.press?(Input::Y)\n      if @textLog\n        log\n      end\n    end\n"
    out = RetrodexSource.apply(src, RetrodexRejuv::SCENE_MAP, "test")
    refute_nil out
    assert_includes out, "# Pause Menu\n    if Input.trigger?(Input::A)\n"
    assert_includes out, "elsif Input.trigger?(Input::L)\n      if @quickSave"
    refute_match(/Input::[BZY]\b/, out)
    RubyVM::AbstractSyntaxTree.parse(out)
    run = "    autorunning = $Settings.autorunning == 0 ? true : false\n\n    if Input.shiftKeyPressed?\n      autorunning = !autorunning\n    end\n"
    assert_equal "    autorunning = false\n\n    if Input.press?(Input::B)\n      autorunning = !autorunning\n    end\n", RetrodexSource.apply(run, RetrodexRejuv::RUN, "test")
  end

  # Choosing what to do the notes are on SELECT; choosing a move SELECT is Mega Evolution.
  def test_rejuv_field_notes
    one = RetrodexRejuv::NOTES_OLD + "        a\n" + RetrodexRejuv::NOTES_OLD2 + "          b\n        end\n      end\n"
    out = RetrodexSource.apply(one + "    menu = 2\n" + one, RetrodexRejuv::NOTES, "test")
    first, second = out.split("    menu = 2\n")
    assert_equal 5, first.scan("Input::X").length
    assert_equal 5, second.scan("RetrodexRejuv::NONE").length
    refute_includes out, "Input::Z"
  end

  # One keyboard frame at a time, as the game asks: E in its Input.update.
  def rejuv_keys
    mod = Module.new do
      class << self
        attr_accessor :now, :before, :secs
        def trigger?(b) now.include?(b) && !before.include?(b) end
        def press?(b) now.include?(b) end
        def repeat?(b) trigger?(b) end
        def release?(b) before.include?(b) && !now.include?(b) end
        def time?(b) now.include?(b) ? secs : 0.0 end
      end
    end
    mod.before = []
    mod.now = []
    mod.singleton_class.prepend(RetrodexRejuv::Buttons)
    %i[@asked @hold @used @since].each { |v| RetrodexRejuv.instance_variable_set(v, nil) }
    lambda do |secs, asks = nil|
      mod.before = mod.now
      mod.now = secs ? [Input::Z] : []
      mod.secs = secs || 0.0
      turbo = mod.trigger?(Input::E)
      [turbo, RetrodexRejuv.log?, asks && mod.trigger?(asks)]
    end
  end

  # The help of a text to type fits its two lines; any other text stays.
  def test_rejuv_typing_help_in_two_lines
    long = "Inserisci il testo con la tastiera.\nPremi ESC per annullare, o ENTER per confermare."
    out = RetrodexRejuv.in_two_lines(long)
    assert_equal 2, out.lines.length
    assert out.lines.all? { |l| l.length < 36 }
    [nil, 'Inventato', "\xE8".b].each { |t| assert_same t, RetrodexRejuv.in_two_lines(t) } # not changed
  end

  # A sound asked for with an old name plays the file of today; the others stay.
  def test_rejuv_sounds_with_an_old_name
    file = Struct.new(:name, :volume)
    base = Class.new { def se_play(se, x: 0) [se, x] end; def bgm_play(bgm, at = 0) [bgm, at] end }
    base.prepend(RetrodexRejuv::Sounds)
    old = file.new("Pok\u00e9mon Healing".b, 80)
    now, x = base.new.se_play(old, x: 3)
    assert_equal ['Pokemon Healing', 80, 3], [now.name, now.volume, x]
    assert_equal "Pok\u00e9mon Healing".b, old.name
    assert_equal ['PRSFX- Belch1', 0], base.new.se_play('PRSFX- Belch')
    same = file.new('Invented', 1)
    assert_same same, base.new.bgm_play(same, 2)[0]
    assert_equal [nil, 0], base.new.bgm_play(nil)
  end

  # Its picture shows the A of a keyboard: on a phone A counts too, only there.
  def test_rejuv_duel_on_the_map
    mod = Module.new { class << self; attr_accessor :now; def press?(b) now == b end end }
    mod.now = Input::C
    mod.singleton_class.prepend(RetrodexRejuv::Buttons)
    saved = [$game_switches, $RETRODEX_DESKTOP]
    $RETRODEX_DESKTOP = nil
    $game_switches = {}
    refute mod.press?(Input::X)
    $game_switches = { RetrodexRejuv::DUEL => true }
    assert mod.press?(Input::X)
    refute mod.press?(Input::A)
    $RETRODEX_DESKTOP = true
    refute mod.press?(Input::X)
  ensure
    $game_switches, $RETRODEX_DESKTOP = saved
  end

  def test_rejuv_y_is_turbo_and_held_the_log
    frame = rejuv_keys
    assert_equal [false, false, nil], frame.call(0.0)
    assert_equal [false, false, nil], frame.call(0.2)
    assert_equal [true, false, nil], frame.call(nil), "let go: turbo"
    assert_equal [false, false, nil], frame.call(nil)
    frame.call(0.0)
    assert_equal [false, true, nil], frame.call(0.5), "held: the log, once"
    assert_equal [false, false, nil], frame.call(0.6)
    assert_equal [false, false, nil], frame.call(nil), "and no turbo after it"
  end

  # A menu that asks for S or D has phone Y for them, and no turbo.
  def test_rejuv_y_in_a_menu
    [Input::Y, Input::Z].each do |key|
      frame = rejuv_keys
      frame.call(nil, key)
      assert_equal [false, false, true], frame.call(0.0, key)
      assert_equal [false, false, false], frame.call(0.5, key)
      assert_equal [false, false, false], frame.call(nil, key)
      frame.call(nil)
      frame.call(nil)
      frame.call(0.0)
      assert_equal [true, false, nil], frame.call(nil), "back on the map"
    end
  end

  def test_rejuv_no_key
    mod = Module.new do
      def self.trigger?(b) raise b.inspect end
      def self.time?(b) raise b.inspect end
      def self.press?(b) raise b.inspect end
      def self.release?(b) raise b.inspect end
      def self.repeat?(b) raise b.inspect end
    end
    mod.singleton_class.prepend(RetrodexRejuv::Buttons)
    %i[trigger? press? release? repeat?].each { |m| refute mod.send(m, RetrodexRejuv::NONE) }
    assert_equal 0.0, mod.time?(RetrodexRejuv::NONE)
  end

  # The Italian patch: Italian for who starts now, never for who already plays.
  def test_rejuv_first_language
    Dir.mktmpdir do |dir|
      rtp = Module.new { define_singleton_method(:getSaveFolder) { dir }; define_singleton_method(:getSaveFileName) { |n| File.join(dir, n) } }
      settings = Struct.new(:language)
      consts = { RTP: rtp, LANGUAGES: { "English" => nil, "Italiano" => "it.dat" } }
      consts.each { |k, v| Object.const_set(k, v) }
      saved = 0
      %i[saveSettings saveClientData].each { |m| Object.define_method(m) { saved += 1 } }
      $Unidata = {}
      $Settings = settings.new(0)
      RetrodexRejuv.first_language
      assert_equal 1, $Settings.language
      assert_operator saved, :>=, 2
      $Settings.language = 0
      RetrodexRejuv.first_language
      assert_equal 0, $Settings.language, "chosen by hand"
      $Unidata = {}
      File.write(File.join(dir, "Game_2.rxdata"), "")
      RetrodexRejuv.first_language
      assert_equal 0, $Settings.language, "a game already begun"
      $Unidata = {}
      RetrodexRejuv.look_for_settings
      RetrodexRejuv.first_language
      assert_equal 1, $Settings.language, "a save brought here without settings"
      $Settings.language = 0
      $Unidata = {}
      File.write(File.join(dir, "Settings.dat"), "")
      RetrodexRejuv.look_for_settings
      RetrodexRejuv.first_language
      assert_equal 0, $Settings.language, "a game begun here in English"
      File.delete(File.join(dir, "Game_2.rxdata"))
      LANGUAGES.delete("Italiano")
      $Unidata = {}
      RetrodexRejuv.first_language
      assert_equal 0, $Settings.language
      refute $Unidata[:retrodex_language], "the patch may come later"
    ensure
      RetrodexRejuv.instance_variable_set(:@no_settings, nil)
      consts.each_key { |k| Object.send(:remove_const, k) }
      %i[saveSettings saveClientData].each { |m| Object.send(:remove_method, m) }
    end
  end

  def test_rejuv_opening_and_dive
    cmd = ->(code, indent, *p) { RPG::EventCommand.new(code, indent, p) }
    list = [cmd.(102, 0, RetrodexRejuv::PC_CHOICES.dup, 3), cmd.(402, 0, 0, 'Keyboard Controls'), cmd.(355, 1, 'page'),
            cmd.(402, 0, 1, 'Gamepad Controls'), cmd.(355, 1, 'pad'), cmd.(402, 0, 2, 'No info needed'), cmd.(0, 1), cmd.(404, 0),
            cmd.(355, 0, 'pbTransferUnderwater(5,7,08)')]
    page = Struct.new(:list).new(list)
    map = Struct.new(:events).new({ 1 => Struct.new(:pages).new([page]) })
    assert RetrodexRejuv.fix_intro(map)
    assert_equal [102, 402, 355, 402, 0, 404, 355], list.map(&:code)
    assert_equal [1, 'No info needed'], list[3].parameters
    assert_equal 2, list[0].parameters[0].length
    refute RetrodexRejuv.fix_intro(map)
    assert_equal 1, RetrodexRejuv.fix_octal(map)
    assert_equal 'pbTransferUnderwater(5,7,8)', list[-1].parameters[0]
    assert_equal 0, RetrodexRejuv.fix_octal(map)
  end

  # The "animated sprites" package gives Mewtwo a move that exists nowhere.
  def test_rejuv_moves_that_do_not_exist
    data = lambda do |moves, eggs, more = nil|
      d = Object.new
      { :@Moveset => moves, :@EggMoves => eggs, :@genderDifferences => more }.each { |k, v| d.instance_variable_set(k, v) }
      d
    end
    girl = data.([[5, :TACKLE], [9, :PSYBURST]], nil)
    mewtwo = data.([[1, :CONFUSION], [78, :PSYBURST], [80, :TACKLE]], %i[PSYBURST TACKLE], { female: girl })
    fine = data.([[1, :TACKLE]], [])
    kept = fine.instance_variable_get(:@Moveset)
    mon = Struct.new(:pokemonData)
    species = { MEWTWO: mon.new({ 0 => mewtwo }), RATTATA: mon.new({ 0 => fine }) }
    base = Class.new do
      def initialize(pkmn) = @pkmn = pkmn
      def loadRuntimeData(*) = (@moves = { TACKLE: 1, CONFUSION: 1 }; :done)
    end
    base.prepend(RetrodexRejuv::Mods)
    assert_equal :done, base.new(species).loadRuntimeData
    assert_equal [[1, :CONFUSION], [80, :TACKLE]], mewtwo.instance_variable_get(:@Moveset)
    assert_equal [:TACKLE], mewtwo.instance_variable_get(:@EggMoves)
    assert_equal [[5, :TACKLE]], girl.instance_variable_get(:@Moveset)
    assert_same kept, fine.instance_variable_get(:@Moveset)
    # No list of moves yet, or something unknown: nothing is dropped, nothing stops.
    RetrodexRejuv.drop_moves(species, {})
    RetrodexRejuv.drop_moves(nil, nil)
    RetrodexRejuv.drop_moves({ A: 1, B: mon.new(nil) }, { TACKLE: 1 })
    assert_equal 2, mewtwo.instance_variable_get(:@Moveset).length
  end

  # ... and kept the pictures of every Pokemon looked at.
  def test_rejuv_strips_let_go
    RetrodexRejuv.free_strips # without the package there is nothing to change
    bitmap = Class.new do
      attr_reader :count
      def dispose = @count = @count.to_i + 1
      def disposed? = @count.to_i > 0
    end
    strip = Class.new do
      attr_reader :own
      def initialize(b) = @blatt = b
      def dispose = @own = true
    end
    wrapper = !Object.const_defined?(:BitmapWrapper)
    Object.const_set(:BitmapWrapper, bitmap) if wrapper
    Object.const_set(:Gen5AnimStreifen, strip)
    2.times { RetrodexRejuv.free_strips }
    assert_equal 1, strip.ancestors.count(RetrodexRejuv::Strips)
    picture = bitmap.new
    one = strip.new(picture)
    2.times { one.dispose }
    assert one.own
    assert_equal 1, picture.count
    strip.new(nil).dispose
  ensure
    Object.send(:remove_const, :Gen5AnimStreifen) if Object.const_defined?(:Gen5AnimStreifen)
    Object.send(:remove_const, :BitmapWrapper) if wrapper
  end

  def test_rejuv_title_menu_and_options
    load = "    addCommand.call(:Options, 1)\n    addCommand.call(:SaveDir, _INTL(\"Save Directory\"))\n      elsif a\n        $Settings.language = pbChooseLanguage\n        saveSettings\n"
    out = RetrodexSource.apply(load, RetrodexRejuv::LOAD, "test")
    refute_includes out, "SaveDir"
    assert_includes out, "pbChooseLanguage\n        RetrodexRejuv.language_chosen\n        saveSettings\n"
    assert_equal "    return false\n", RetrodexSource.apply("    return GAME_VERSION != 'dev' && @@server\n", RetrodexRejuv::UPDATER, "test")
  end

  # A quest without a reward: looking for the translation of nil closed the game.
  def test_rejuv_missing_texts
    src = "class Finder\n  def self.stringToKey(str)\n    if str[/\\s{2,}/]\n      key = str.clone\n      key.squeeze!(' ')\n      return key\n    end\n    return str\n  end\nend\n"
    out = RetrodexSource.apply(src, RetrodexRejuv::TEXT_KEY, "test")
    finder = Module.new
    finder.module_eval(out)
    key = finder::Finder.method(:stringToKey)
    [nil, 7, :word, [1], "", "one"].each { |v| assert_equal v, key.call(v) }
    assert_equal "two words", key.call("two  words")
    assert_equal "two words", key.call("two  words".freeze)
  end

  # Our sentences: found by the code of the original, after the patch's own.
  def test_rejuv_words
    words = RetrodexRejuvWords
    table = words.table
    assert_operator table.length, :>, 200
    assert table.all? { |code, text| code =~ /\A[0-9a-z]{13}\z/ && !text.empty? }
    assert_equal RetrodexRejuvWords::WORDS.lines.length, table.length, "a code twice"
    assert_equal words.code("a made up line"), words.code("  a made\r\nup   line ")
    refute_equal words.code("a made up line"), words.code("a made up lines")
    words.instance_variable_set(:@table, { words.code("press it") => 'Premi {L}: ~e8 la \gg[prima|seconda].' })
    assert_nil words.find("something else")
    assert_nil words.find(nil)
    label = RetrodexControls.label('L')
    assert_equal "Premi #{label}: \u00e8 la \\gg[prima|seconda].", words.find("press it")
    mt = Module.new do
      def self.getFromHash(_type, key) key == "known" ? "della patch" : key end
      def self.getFromMapHash(_type, key) key end
    end
    RetrodexKeyTexts.hook(mt)
    RetrodexKeyTexts.extra = ->(key, text) { key == text ? words.find(key) || text : text }
    words.instance_variable_set(:@table, { words.code("known") => 'nostra', words.code("new") => 'nostra' })
    assert_equal "della patch", mt.getFromHash(0, "known")
    assert_equal "nostra", mt.getFromHash(0, "new")
    assert_equal "nostra", mt.getFromMapHash(0, "new")
    assert_equal "other", mt.getFromHash(0, "other")
    assert words.same?("a  b\nc ", "a b\nc")
    refute words.same?("a b", "c d")
    refute words.same?(nil, "c d")
  ensure
    RetrodexKeyTexts.extra = nil
    words.instance_variable_set(:@table, nil)
  end

  # Every word of the menus' pictures has its letters and fits its place.
  def test_rejuv_bars
    bars = RetrodexRejuvBars
    bars::TYPES.each do |kind, word|
      assert bars.wide(word, :lean) <= 32, word
      assert bars.wide(word, :tall) <= 42 || bars.wide(word, :lean) <= 42, word
      assert bars.wide(bars::SHORT.fetch(word, word), :lean) <= 24, word if bars::SEEN["riftdex/type#{kind}"]
    end
    bars::STATUSES.each_value { |word| assert bars.wide(word, :low) <= 14, word }
    %w[ESCI MAPPE CERCA CAMPO B X L R PS ESP].each { |word| assert bars.wide(word, :bar) <= 30, word }
    ['ORDINA SEL:NOME/X:TIPO', 'A:NOME/Z:TIPO/S:NUM.', 'SORT: SEL:NAME/X:TYPE'].each { |word| assert bars.wide(word, :tiny) <= 90, word }
    bars::SEEN.each_key do |name|
      assert name =~ /\A(?:icons|riftdex|pokedex|party|battle)\//, name
      assert "Graphics/#{'Pictures/' unless name.start_with?('icons')}#{name}" =~ bars::PICTURES, name
      assert_equal name, $1
    end
    assert_nil "Graphics/Pictures/Bag/bag1" =~ bars::PICTURES
    bars::SIGNS.each_key do |name|
      assert bars::OWN[name], name
      assert "Graphics/Pictures/#{name}" =~ bars::PICTURES, name
    end
    assert bars.wide("PUNTA", :short, gap: 2) * 6 <= 144 && %w[PERSO VINTO].all? { |word| bars.wide(word, :tall) * 6 <= 144 }
    assert "Graphics/Titles/start" =~ bars::PICTURES && bars::OWN[$1.downcase]
    "PREMIINVIOPRESSA".each_char { |letter| assert_equal 5, bars.rows(letter, :bar).length, letter }
    assert_equal ["#...#", "#...#", "#...#", ".#.#.", "..#.."], bars.rows("V", :bar)
    assert bars.wide("SQUADRA", :tall, bold: true) <= 70 && bars.wide("CREDITI", :tall, bold: true) <= 48
  end

  # An achievement reached: three lines, numbers kept.
  def test_rejuv_achievement
    rejuv = RetrodexRejuv
    keep = %i[italian? speak].to_h { |m| [m, rejuv.method(m)] }
    rejuv.define_singleton_method(:italian?) { true }
    rejuv.define_singleton_method(:speak) { |t| "<#{t}>" }
    assert_equal "<Wow!>\n<Long Walk> (Livello 3)\n<Points>: 12", rejuv.reached("Wow!\nLong Walk (Level 3)\nPoints: 12")
  ensure
    keep.each { |m, f| rejuv.define_singleton_method(m, f) }
  end

  # Reached where there is no map (the Pokegear): a message, not an error.
  def test_rejuv_achievement_without_a_map
    line = '          if $scene.spriteset == nil'
    was = RetrodexRejuv::ACHIEVEMENTS.last
    now = line.sub(was[0]) { was[1] }
    refute_equal line, now
    before = $scene
    said = ->(scene) { $scene = scene; eval("#{now} then :message else :card end") }
    assert_equal :message, said.(Object.new)
    assert_equal :message, said.(Struct.new(:spriteset).new(nil))
    assert_equal :card, said.(Struct.new(:spriteset).new(1))
  ensure
    $scene = before
  end

  # A choice inside a message: the name alone is translated, by the patch in
  # any of its lists or by us; its price and level stay.
  def test_rejuv_choices
    rejuv, words = RetrodexRejuv, RetrodexRejuvWords
    mt = Module.new do
      def self.getFromHash(type, key)
        return "Pepita Finta" if type == :Items && key == "Mock Nugget"
        RetrodexRejuvWords.find(key) || key
      end
    end
    Object.const_set(:MessageTypes, mt)
    words.instance_variable_set(:@table, { words.code("Mock Nugget") => 'nostra', words.code("Go home") => 'A casa' })
    italian = rejuv.method(:italian?)
    rejuv.define_singleton_method(:italian?) { true }
    assert_equal "Pepita Finta (x4)", rejuv.choice(" Mock Nugget (x4)")
    assert_equal "A casa", rejuv.choice("Go home ")
    assert_equal "A casa | Liv. cons. 12", rejuv.choice("Go home | Rec Lv. 12")
    assert_equal "Someone (Hot!!)", rejuv.choice("Someone (Hot!!)")
    assert_equal "", rejuv.choice("")
    assert_equal "A casa", words.find("Go home"), "ours are back after a choice"
    rejuv.define_singleton_method(:italian?) { false }
    assert_equal " Go home | Rec Lv. 12", rejuv.choice(" Go home | Rec Lv. 12")
  ensure
    rejuv.define_singleton_method(:italian?, italian) if italian
    words.instance_variable_set(:@table, nil)
    Object.send(:remove_const, :MessageTypes) if defined?(MessageTypes)
  end

  # Signs the game reads in a text must be whole in ours too.
  def test_rejuv_words_signs
    RetrodexRejuvWords.table.each_value do |text|
      assert_equal text.count('['), text.scan(/\\gg\[[^\[\]]*\|[^\[\]]*\]/).length + text.scan(/\[/).length - text.scan('\\gg[').length, text
      assert_empty text.scan(/\{(?!\d+\}|[LR]\}|movesOr\})/), text
      assert_empty text.scan(/~(?!\h\h|u\h{4})/), text
    end
  end

  # Only a picture that we know, only in the language or with the buttons it is for.
  def test_rejuv_pictures
    art = RetrodexRejuvArt
    assert_equal art::DRAW.keys.sort, art::LOOK.keys.sort
    assert art::LOOK.values.all? { |v| v =~ /\A\h{192}\z/ }
    ['Graphics/Pictures/Difficulty_2', 'graphics\\pictures\\battle/battleCommandButtons.png'].each { |f| assert_match art::PICTURES, f }
    ['Graphics/Pictures/Difficulty_20', 'Graphics/Pictures/NEW UI/battleCommandButtons'].each { |f| refute_match art::PICTURES, f }
    picture = Class.new do
      attr_accessor :bright
      def width; 512 end
      def height; 384 end
      def get_pixel(_x, _y) Color.new(bright, bright, bright) end
    end.new
    picture.bright = 80
    assert_equal '5' * 192, art.look(picture)
    refute art.known?(picture, 'difficulty_1')
    letters = art::LETTERS
    art::COMMANDS.each_value { |word, _| word.each_char { |c| assert letters[c], c } }
    assert letters.values.all? { |rows| rows.length == 8 && rows.map(&:length).uniq.length == 1 }
  end

  # A quest title is one line: thin letters (8 wide here, 12 the bold), then smaller.
  def test_rejuv_quest_title_in_one_line
    Object.define_method(:getFormattedText) do |bitmap, _x, _y, _w, _h, text, _line|
      size = (text[/<fs=(\d+)>/, 1] || bitmap.font.size).to_i
      each = (text.include?('<b>') ? 12 : 8) * size / 24.0
      text.gsub(/<.*?>/, '').chars.each_with_index.map { |c, i| [c, i * each, 0, each, 32] }
    end
    bitmap = Struct.new(:font).new(Struct.new(:size).new(24))
    assert_equal "<b>#{'a' * 10}</b>", RetrodexRejuv.one_line(bitmap, "<b>#{'a' * 10}</b>", 120)
    assert_equal 'a' * 15, RetrodexRejuv.one_line(bitmap, "<b>#{'a' * 15}</b>", 120)
    assert_equal "<fs=18>#{'a' * 20}</fs>", RetrodexRejuv.one_line(bitmap, 'a' * 20, 120)
  ensure
    Object.send(:remove_method, :getFormattedText)
  end

  # A translation wraps the game's lookup after ours: once each, never for ever.
  def test_key_texts_wrapped_again
    mt = Module.new do
      def self.getFromHash(_type, key) "game #{key}" end
      def self.getFromMapHash(_type, key) "map #{key}" end
    end
    RetrodexKeyTexts.hook(mt)
    RetrodexKeyTexts.hook(mt)
    mt.singleton_class.class_eval do
      alias_method :getFromHash_before, :getFromHash
      def getFromHash(type, key) "patch #{getFromHash_before(type, key)}" end
    end
    2.times { assert_equal "patch game word", mt.getFromHash(0, "word") }
    assert_equal "map word", mt.getFromMapHash(0, "word")
  end

  def test_rejuv_quest_words
    Object.const_set(:LANGUAGES, { "English" => nil, "Italiano" => "it.dat" })
    settings = Struct.new(:language)
    $Settings = settings.new(0)
    assert_equal 'Reward: ', RetrodexRejuv.say('Reward: ')
    $Settings = settings.new(1)
    assert_equal 'Ricompensa: ', RetrodexRejuv.say('Reward: ')
    assert_equal 'Missioni attive', RetrodexRejuv.quest_title('Active')
    assert_equal 'anything', RetrodexRejuv.say('anything')
    used = (RetrodexRejuv::QUESTS + RetrodexRejuv::QUEST_NOTICES).flat_map { |_, new| new.scan(/say\('(.*?)'\)/).flatten }
    assert_empty used - RetrodexRejuv::QUEST_WORDS.keys
  ensure
    Object.send(:remove_const, :LANGUAGES)
  end

  # The notices of a quest: our words, with the colour and the sound as they were.
  def test_rejuv_quest_notices
    rejuv = RetrodexRejuv
    italian = rejuv.method(:italian?)
    line = ->(a, z) { "Kernel.pbMessage(_INTL(\"\\\\se[{1}]<ac><c2=\#{colorQuest(\"red\")}>#{a}</c2>\\n#{z}</ac>\", QUEST_JINGLE)) if !silent\n" }
    all = [['New quest discovered!', 'Check your quest log for more details!'], ['Quest failed!', 'Your quest log has been updated!'],
           ['Quest completed!', 'Your quest log has been updated!'], ['New task added!', 'Your quest log has been updated!']]
    out = RetrodexSource.apply(all.map { |a, z| line[a, z] }.join, rejuv::QUEST_NOTICES, 'test')
    refute_nil out
    shown = lambda do |on|
      rejuv.define_singleton_method(:italian?) { on }
      out.scan(/_INTL\((".*"), QUEST_JINGLE\)/).map { |text,| Object.new.instance_eval("def colorQuest(_) 'AB' end; #{text}") }
    end
    assert_equal "\\se[{1}]<ac><c2=AB>Quest completed!</c2>\nYour quest log has been updated!</ac>", shown[false][2]
    assert_equal "\\se[{1}]<ac><c2=AB>Missione completata!</c2>\nIl registro missioni \u00e8 aggiornato!</ac>", shown[true][2]
    assert(shown[true].all? { |t| t !~ /quest/i })
  ensure
    rejuv.define_singleton_method(:italian?, italian)
  end

  # Letters of 10, the narrow ones of 8, the small ones of 7 and 6.
  def rejuv_boxes
    font = Struct.new(:name, :size)
    bitmap = Struct.new(:font) { def disposed?; false end }.new(font.new('Big', 30))
    names = { pbSmallFontName: 'Small', pbNarrowFontName: 'Narrow' }
    names.each { |m, n| Object.define_method(m) { n } }
    each = { ['Big', 30] => 10, ['Narrow', 31] => 8, ['Small', 25] => 7, ['Small', 23] => 6 }
    Object.define_method(:getLineBrokenChunks) { |b, text, width, *_| (text.length * each[[b.font.name, b.font.size]] / width.to_f).ceil.times.map { |i| ['a', 0, i * 32] } }
    Object.define_method(:getFormattedText) do |b, _x, _y, width, _h, text, _line|
      wide = each[[text[/<fn=(.*?)>/, 1] || b.font.name, (text[/<fs=(\d+)>/, 1] || b.font.size).to_i]]
      text.gsub(/<.*?>/, '').chars.each_with_index.map { |c, i| [c, i * wide % width, i * wide / width * 32, wide, 32] }
    end
    italian = RetrodexRejuv.method(:italian?)
    RetrodexRejuv.define_singleton_method(:italian?) { true }
    yield bitmap
    assert_equal ['Big', 30], bitmap.font.to_a
  ensure
    (names.keys + %i[getLineBrokenChunks getFormattedText]).each { |m| Object.send(:remove_method, m) }
    RetrodexRejuv.define_singleton_method(:italian?, italian)
  end

  def test_rejuv_text_longer_than_its_box
    rejuv = RetrodexRejuv
    rejuv_boxes do |b|
      assert_nil rejuv.fit_lines(b, 100, 5, 'a' * 50, 32), 'five lines of five: as it was'
      assert_equal [['Narrow', 31, 23], 32, 0], rejuv.fit_lines(b, 100, 5, 'a' * 60, 32)
      assert_equal [['Small', 25, 19], 32, 0], rejuv.fit_lines(b, 100, 5, 'a' * 70, 32)
      kind, step, up = rejuv.fit_lines(b, 100, 2, 'a' * 40, 32)
      lines = (40 * { 25 => 7, 23 => 6 }[kind[1]] / 100.0).ceil
      top = (32 - kind[2]) / 2 - up
      assert_includes 0..4, top, 'inside the edge above'
      assert_operator top + (lines - 1) * step + kind[2], :<=, 64, 'the last line is inside too'
      rejuv.define_singleton_method(:italian?) { false }
      assert_nil rejuv.fit_lines(b, 100, 5, 'a' * 500, 32), 'English is never touched'
      rejuv.define_singleton_method(:italian?) { true }
    end
  end

  # The right column makes room, a long row has narrower letters.
  def test_rejuv_pokedex_rows
    rejuv_boxes do |b|
      left = ['a' * 24, 'b' * 5, 'c' * 50, '', { 0 => 'd' * 10, 104 => 'e' * 40 }, { 104 => 'f' * 5 }]
      rows = RetrodexRejuv.dex_rows(b, left, ['z' * 10, 'y', '', '', '', ''], 224, 460)
      row = ->(n) { rows.select { |r| r[2] == n } }
      assert_equal [['a' * 24, 0], ['z' * 10, 254]], row[0].map { |r| r[0, 2] }
      assert_equal [['b' * 5, 0], ['y', 224]], row[1].map { |r| r[0, 2] }
      assert_equal "<fn=Narrow><fs=31>#{'c' * 50}</fs></fn>", row[2][0][0]
      assert_equal [0, 80, 80], (row[4] + row[5]).map { |r| r[1] }, 'the items stay one under the other'
      assert_equal [false, true, true], (row[4] + row[5]).map { |r| r[3] }
      tight = RetrodexRejuv.dex_rows(b, ['', '', '', '', { 0 => 'd' * 10, 104 => "  <icon=x>  #{'e' * 90}" }, ''], [''] * 6, 224, 460)
      assert(tight.any? { |r| r[0].include?("<icon=x>e") })
    end
  end

  # Single words between two names, in English as the game has them.
  def test_rejuv_single_words
    rejuv = RetrodexRejuv
    italian = rejuv.method(:italian?)
    blessing = "ret += \"and \" if v == value[-2]\nret += \"or \" if v == value[-2]\nret += \"and \" if v == value[-2]\nret += \"-type\" if v == value[-1]\nvalue = getTypeName(value) + \"-type\"\n"
    out = RetrodexSource.apply(blessing, rejuv::JOINED, 'test')
    refute_match(/"(?:and |or |-type)"/, out)
    charge = RetrodexSource.apply("accstring = sprintf(\"Used\")\naccstring = sprintf(\"Charge: %d/%d\",1, 3)\n", rejuv::CHARGE, 'test')
    forecast = RetrodexSource.apply("cmd = Kernel.pbMessage(\"Reroll forecast?\", [1], -1)\n", rejuv::FORECAST, 'test')
    said = ->(on) { rejuv.define_singleton_method(:italian?) { on }; (out + charge + forecast).scan(/RetrodexRejuv\.say\('([^']*)'\)/).flatten.map { |w| rejuv.say(w) } }
    words = ['and ', 'or ', 'and ', '-type', '-type', 'Used', 'Charge: %d/%d', 'Reroll forecast?']
    assert_equal words, said[false]
    assert(said[true].zip(words).all? { |x, y| x != y })
    assert_equal 'Carica: 1/3', format(rejuv.say('Charge: %d/%d'), 1, 3)
  ensure
    rejuv.define_singleton_method(:italian?, italian)
  end

  # The cards of the RiftDex: known pictures, words with letters that fit.
  def test_rejuv_riftdex
    bars = RetrodexRejuvBars
    bars::RIFTS.each do |name, (ability, *types)|
      assert bars::SIGNS["riftdex/#{name}"], name
      ability.to_s.split('|').each { |word| assert bars.wide(word, :short) <= 59, word }
      types.each { |word| assert_includes bars::TYPES.values, word }
    end
    assert bars.wide('NESSUN DATO', :short) <= 46 && bars.wide('CORROTTI', :tall, gap: 2, bold: true) <= 66
    data = { name: 'Rift', desc: 'Text', form: 'Rift', x: 3 }
    keep = RetrodexRejuv.method(:speak)
    RetrodexRejuv.define_singleton_method(:speak) { |t| "<#{t}>" }
    assert_equal({ name: '<Rift>', desc: '<Text>', form: 'Rift', x: 3 }, RetrodexRejuv.rift(data))
    assert_nil RetrodexRejuv.rift(nil)
  ensure
    RetrodexRejuv.define_singleton_method(:speak, keep) if keep
  end

  # The last pictures with English words: known ones only, letters that exist, places that fit.
  def test_rejuv_last_pictures
    bars = RetrodexRejuvBars
    names = %w[naming/namingmode naming/namingcontrols voltorb\ flip/memo voltorb\ flip/boardbg pokedex/pokedexmapfocus blessingui/blessingoverlay gameover_3 runestory_8 sakibrainstorming sakibrainstorming1]
    names.each { |n| assert bars::SIGNS[n] && bars::OWN[n], n }
    ['Naming/namingMode', 'Naming/namingControls.png', 'Voltorb Flip/memo', 'BlessingUI/blessingOverlay', 'GameOver_3', 'RuneStory_8', 'SakiBrainStorming1'].each { |n| assert_match bars::PICTURES, "Graphics/Pictures/#{n}" }
    assert_match bars::PICTURES, 'Graphics/Icons/fieldBurn'
    refute_match bars::PICTURES, 'Graphics/Pictures/GameOver_2'
    refute_match bars::PICTURES, 'Graphics/Pictures/RuneStory_18'
    %w[burn faint freeze poisonstatus sleep nofreeze nosleep allstat].each do |kind|
      assert bars::SEEN["icons/field#{kind}"], kind
      assert bars.wide(bars::STATUSES[kind], :low) <= 16, kind
    end
    ['SELECT', 'TASTO A', 'TASTO X', 'TASTO S'].each { |word| assert bars.wide(word, :short) <= 32, word }
    ['CERCA', 'TASSI'].each { |word| assert bars.wide(word, :bar) <= 27, word }
    assert bars.wide('CANC', :tall, bold: true) <= 28
  end

  def test_rejuv_followers_of_a_mod
    out = RetrodexSource.apply("    $PokemonStorage         = 1\n\n" + RetrodexRejuv::FOLLOWERS[0][0], RetrodexRejuv::FOLLOWERS, 'test')
    assert_operator out.index('leave_followers'), :<, out.index('awaitRuntimeData')
    kept = $PokemonGlobal
    there = false
    RetrodexRejuv.singleton_class.send(:alias_method, :mod_kept, :followers_mod?)
    RetrodexRejuv.define_singleton_method(:followers_mod?) { there }
    list = %w[PartyFollower Melia PartyFollower6 PartyFollowers].map { |n| [nil] * 8 + [n] } + [[nil] * 9]
    $PokemonGlobal = Struct.new(:dependentEvents).new(list.dup)
    RetrodexRejuv.leave_followers
    assert_equal ['Melia', 'PartyFollowers', nil], $PokemonGlobal.dependentEvents.map { |e| e[8] }
    there = true
    $PokemonGlobal.dependentEvents = list.dup
    RetrodexRejuv.leave_followers
    assert_equal 5, $PokemonGlobal.dependentEvents.length
    $PokemonGlobal.dependentEvents = nil
    there = false
    RetrodexRejuv.leave_followers
  ensure
    $PokemonGlobal = kept
    RetrodexRejuv.singleton_class.send(:alias_method, :followers_mod?, :mod_kept)
  end

  def test_rejuv_events_step_on_the_player_with_the_followers_mod
    kept = Object.const_defined?(:Game_Character) ? Object.send(:remove_const, :Game_Character) : nil
    player = $game_player
    Object.const_set(:Game_Character, Class.new do
      attr_accessor :through, :character_name
      def initialize(name, through) = (@character_name, @through = name, through)
      def passableEx?(_x, _y, _d, _strict = false) = @through || @character_name == '' ? :game : false
    end)
    RetrodexRejuv.free_events # without the mod nothing changes
    assert_equal false, Game_Character.ancestors.include?(RetrodexRejuv::Passing)
    Object.const_set(:PokemonFollowersGameCharacterPatch, Module.new { def passableEx?(*) = :mod })
    Game_Character.prepend(PokemonFollowersGameCharacterPatch)
    2.times { RetrodexRejuv.free_events }
    $game_player = Game_Character.new('', true)
    seen = [['ball', true], ['', false], ['ball', false]].map { |c| Game_Character.new(*c).passableEx?(1, 1, 4) }
    assert_equal [:game, :game, :mod, :mod], seen + [$game_player.passableEx?(1, 1, 4, true)]
  ensure
    $game_player = player
    RetrodexRejuv::Passing.game = nil
    Object.send(:remove_const, :PokemonFollowersGameCharacterPatch) if defined?(::PokemonFollowersGameCharacterPatch)
    Object.send(:remove_const, :Game_Character) if defined?(::Game_Character)
    Object.const_set(:Game_Character, kept) if kept
  end

  def test_rejuv_companions_on_the_edge
    out = RetrodexSource.apply(RetrodexRejuv::EDGE[0][0] + "          1\n        end\n", RetrodexRejuv::EDGE, 'test')
    [[nil, false], [[1, 2, 3], true]].each { |place, good| assert_equal good, eval("tile = #{place.inspect}; i = 1\n#{out}passable") }
  end

  def test_rejuv_mods_beside_the_game
    out = RetrodexSource.apply(RetrodexRejuv::LOOSE_MODS[0][0], RetrodexRejuv::LOOSE_MODS, 'test')
    assert out.end_with?("end\n    RetrodexRejuv.loose_mods\n")
    here = Dir.pwd
    run = lambda do |files|
      $loose = []
      Dir.mktmpdir do |dir|
        Dir.chdir(dir)
        %w[Followers patch patch/Mods patch/Mods/Followers].each { |d| Dir.mkdir(d) if files.any? { |f| f.start_with?("#{d}/") } }
        files.each { |f| File.write(f, "$loose << [#{File.basename(f).inspect}, 'patch/Mods/Followers/001']") }
        RetrodexRejuv.loose_mods
        assert_equal files.sort, Dir.glob('**/*').select { |f| File.file?(f) }.sort
      ensure
        Dir.chdir(here)
      end
      $loose
    end
    beside = %w[M44Followers1.2.4.2.rb M44Followers1.2.3.rb PokemonFormItems.rb Followers/001.png Other.rb]
    assert_equal [['M44Followers1.2.4.2.rb', 'Followers/001'], ['PokemonFormItems.rb', 'Followers/001']], run.(beside)
    assert_equal [], run.(beside + ['patch/Mods/M44Followers1.2.3.rb'])
    assert_equal [], run.(%w[PokemonFormItems.rb Other.rb])
    assert_equal [['M44Followers1.2.4.2.rb', 'patch/Mods/Followers/001']], run.(%w[M44Followers1.2.4.2.rb patch/Mods/PokemonFormItems.rb patch/Mods/Followers/001.png Followers/001.png])
  ensure
    Dir.chdir(here) if here
    $loose = nil
  end

  def test_rejuv_coins
    line = "pbDrawShadowText(@sprites[\"text\"].bitmap, 8, 82, 118, 26, _INTL(\"Earned coins\"), Color.new(60, 60, 60), Color.new(150, 190, 170), 1)"
    out = RetrodexSource.apply(line.sub('82', '16').sub('Earned', 'Your') + "\n" + line + "\n", RetrodexRejuv::COINS, 'test')
    assert_includes out, "RetrodexRejuv.fit_row(@sprites[\"text\"].bitmap, _INTL(\"Earned coins\"), 114) { #{line} }"
    font = Struct.new(:name, :size)
    bitmap = Struct.new(:font) { def text_size(t) = Struct.new(:width).new(t.length * { 'Big' => 10, 'Narrow' => 8 }.fetch(font.name, 7)) }.new(font.new('Big', 30))
    rejuv_boxes do
      seen = [5, 11, 40].map { |n| used = nil; RetrodexRejuv.fit_row(bitmap, 'a' * n, 100) { used = bitmap.font.to_a }; used }
      assert_equal [['Big', 30], ['Narrow', 31], ['Small', 23]], seen
      assert_equal ['Big', 30], bitmap.font.to_a
    end
  end

  def test_reunion_universe_map_legend
    code = "    :FR => 'Shift: Lista',\n    :EN => 'Shift: List'\n    :FR => 'Ctrl +/-: Zoom',\n    :EN => 'Ctrl +/-: Zoom'\n" \
           "    :FR => 'Invio/Clic: Dettagli',\n    :EN => 'Enter/Clic: Detail'\n"
    group = RetrodexEssentialsFixes::PLUGINS.find { |w, _| w.include?('legend') }[1]
    out = RetrodexSource.apply(code, group, "t")
    shown = ->(pc) { RetrodexControls.stub(:keyboard?, pc) { out.lines.map { |l| eval("{#{l.chomp.delete_suffix(',')}}").values[0] } } }
    assert_equal ['X: Lista', 'X: List', 'R +/-: Zoom', 'R +/-: Zoom', 'A: Dettagli', 'A: Detail'], shown.call(false)
    assert_equal ['Shift: Lista', 'Shift: List', 'Ctrl +/-: Zoom', 'Ctrl +/-: Zoom', 'Invio/Clic: Dettagli', 'Enter/Clic: Detail'], shown.call(true)
  end

  def test_reborn_y_shows_stat_stages_in_battle
    raw = Module.new do
      def self.down; @down ||= []; end
      def self.trigger?(b, *r) down.include?(b) end
    end
    raw.singleton_class.prepend(RetrodexReborn::Buttons)
    raw.down.replace([Input::Z])
    battle = Class.new { def pbStartBattle; yield; end }
    battle.prepend(RetrodexReborn::Battle)
    battle.new.pbStartBattle do
      assert raw.trigger?(Input::CTRL), "Y = stat stages in battle"
      refute raw.trigger?(Input::E), "no turbo in battle"
    end
    refute RetrodexReborn.in_battle?
    refute raw.trigger?(Input::CTRL)
    assert raw.trigger?(Input::E), "turbo outside battle"
  end

  def test_pc_store_on_empty_party_slot
    screen = Class.new do
      attr_reader :stored
      def initialize(storage) @storage = storage end
      def pbStore(selected, heldpoke) @stored = true; @storage[selected[0], selected[1]].mail end
      def pbPlace(selected) @placed = selected end
      attr_reader :placed
    end
    screen.prepend(RetrodexStoreGuard::Store)
    storage = Object.new
    def storage.[](box, i) i == 0 ? Struct.new(:mail).new(nil) : nil end
    s = screen.new(storage)
    assert_nil s.pbStore([-1, 3], nil)
    assert_nil s.stored, "empty slot: nothing stored"
    s.pbStore([-1, 3], :held)
    assert_equal [-1, 3], s.placed, "held Pokemon placed on the empty slot"
    assert_nil s.stored
    s.pbStore([-1, 0], nil)
    assert s.stored, "a Pokemon is stored as before"
  end

  # Re:Union (Auto Multi Save 'Auto Multi Save.rb' lines 280-285, 332).
  def test_reunion_title_controls
    src = "      commands[cmd_update=commands.length]=_INTL(\"Check for Update\") #plugin auto update\n" \
          "      commands[cmd_debug = commands.length]     = _INTL('Debug') if $DEBUG\n" \
          "      commands[cmd_quit = commands.length]      = _INTL('Quit Game')\n" \
          "        when cmd_update  #plugin auto update\n          validate_game_version_and_update(true)\n" \
          "        when cmd_debug\n          pbFadeOutIn { pbDebugMenu(false) }\n"
    out = RetrodexSource.apply(src, RetrodexReunion::TITLE_MENU, "t")
    assert_includes out, "commands[cmd_retrodex_controls] = RetrodexControls.pick(RetrodexReunion::MENU)\n      commands[cmd_quit"
    assert_includes out, "when cmd_retrodex_controls\n          pbFadeOutIn { RetrodexReunion.show_controls }\n        when cmd_debug\n"
    RubyVM::InstructionSequence.compile("def x\ncase 1\n" + out.lines.grep(/^        when|^          /).join + "end\nend\n") rescue flunk("compile")
    rows = RetrodexReunion::ROWS
    assert_equal %w[it en es fr], rows.keys
    assert rows.values.all? { |r| r.map(&:first) == rows['it'].map(&:first) }
  end

  def test_reunion_page_down_on_r
    input = Module.new do
      def self.press?(b) b == Input::R end
    end
    input.singleton_class.prepend(RetrodexReunion::Buttons)
    $game_temp = Struct.new(:in_battle).new(false)
    assert input.press?(Input::Y), "phone R pages down outside battles"
    $game_temp.in_battle = true
    assert !input.press?(Input::Y), "R is the type chart in battle"
    assert input.press?(Input::R)
  ensure
    $game_temp = nil
  end

  # Opalo report 66: ZeroDivisionError in pbRoughDamage (defense 0).
  def test_zero_defense
    old = "    damage=(((2.0*attacker.level/5+2).floor*basedamage*atk/defense).floor/50).floor+2\r\n"
    new = "    damage = ((((2.0 * user.level / 5) + 2).floor * baseDmg * atk / defense).floor / 50).floor + 2\n"
    out = RetrodexEssentialsFixes.fix_script(old + new, "t")
    assert_equal 2, out.scan("[defense, 1].max").length
    attacker = Struct.new(:level).new(5)
    basedamage, atk, defense = 40, 10, 0
    assert_equal 2 + ((((2.0*5/5+2).floor*40*10/1).floor/50).floor), eval(out.lines[0].strip.sub("damage=", ""))
    assert_nil RetrodexEssentialsFixes.fix_zero_defense("x = atk / defense.to_f")
  end

  # Report 236: the Lure Ball in a battle that was not met in the grass or by fishing.
  def test_lure_ball_without_an_encounter
    ["$PokemonTemp.encounterType", "$game_temp.encounter_type"].each do |type|
      line = "  catchRate *= multiplier if GameData::EncounterType.get(#{type}).type == :fishing\r\n"
      out = RetrodexEssentialsFixes.fix_lure_ball(line)
      assert_equal "  catchRate *= multiplier if #{type} && GameData::EncounterType.get(#{type}).type == :fishing\r\n", out
      assert_nil RetrodexEssentialsFixes.fix_lure_ball(out)
      kinds = Struct.new(:type)
      run = lambda do |met|
        code = out.gsub(type, "met").gsub("GameData::EncounterType.get(met)", "(met ? kinds.new(met) : raise(ArgumentError))")
        catchRate = 10
        multiplier = 3
        eval(code)
        catchRate
      end
      assert_equal [10, 30, 10], [nil, :fishing, :land].map(&run)
    end
    assert_nil RetrodexEssentialsFixes.fix_lure_ball("  if GameData::EncounterType.get($PokemonTemp.encounterType).type != :land ||")
  end

  def test_item_storage_pairs
    scene = Class.new { def pbChooseItem; [:POTION, 1]; end }
    scene.prepend(RetrodexItemPairs::Choose)
    assert_equal :POTION, scene.new.pbChooseItem
    Object.class_eval { def getItemName(item) item.to_s end; private :getItemName }
    RetrodexItemPairs.wrap_name
    assert_equal "POTION", send(:getItemName, [:POTION, 3])
    assert_equal "POTION", send(:getItemName, :POTION)
    win = Class.new { def initialize(v) @v = v end; def item; @v; end }
    win.prepend(RetrodexItemPairs::Entry)
    $cache = Struct.new(:items).new({})
    assert_nil win.new(0).item
    assert_equal :POTION, win.new(:POTION).item
    $cache = nil
    assert_equal 0, win.new(0).item
  ensure
    Object.class_eval do
      remove_method :getItemName rescue nil
      remove_method :retrodex_item_name rescue nil
    end
  end

  # What stands before a method of the game passes its named values on as well:
  # with *args alone Ruby 3 makes one more plain value of them, an error in the game.
  def test_wrappers_of_the_games_pass_named_values
    lines = File.readlines(File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__))
    lost = lines.grep(/\bdef (?:self\.)?(?:pb[A-Z]|getItemName)\w*\([^)]*\*\w/).reject { |l| l.include?("**") }
    assert_equal [], lost.map(&:strip)
  end

  # A stat that goes up or down, said in Italian from end to end.
  def test_rejuv_stat_change
    RetrodexRejuv.stub(:italian?, true) do
      assert_equal 'Pippo: Attacco diminuisce!', RetrodexRejuv.stat_change('Pippo', 'Attacco', true, 1, 1)
      assert_equal 'Pippo: Difesa aumenta di molto!', RetrodexRejuv.stat_change('Pippo', 'Difesa', false, 2, 1)
      assert_equal 'Pippo: Attacco e Difesa diminuiscono moltissimo!', RetrodexRejuv.stat_change('Pippo', 'Attacco e Difesa', true, 3, 2)
    end
    RetrodexRejuv.stub(:italian?, false) { assert_nil RetrodexRejuv.stat_change('Pippo', 'Attack', true, 1, 1) }
    line = "        messagetext = _INTL(message, pbThis, statstring, statdirection, harsh)\n"
    out = RetrodexSource.apply(line, RetrodexRejuv::STATS, "test")
    assert_includes out, 'RetrodexRejuv.stat_change(pbThis, statstring, statdrop, magnitude, stats.length) || _INTL('
  end

  # Why a stat changes, and names with their article after another word.
  def test_rejuv_battle_words
    who = Struct.new(:pbThis, :getFieldAbilityFlavorString).new('Il Pippo nemico', 'fumo')
    RetrodexRejuv.stub(:italian?, true) do
      say = ->(why, drop, much, count) { RetrodexRejuv.joined(RetrodexRejuv.stat_cause(who, why, 'Attacco', drop, much, count, who)) }
      assert_equal 'Il Pippo nemico: Attacco diminuisce per i fischi della folla!', say[:CrowdBoo, true, 1, 1]
      assert_equal "Il Pippo nemico: Attacco diminuisce di molto per l'aura frantumante del Pippo nemico!", say[:bossShieldOpp, true, 2, 1]
      assert_equal 'Il Pippo nemico: Attacco aumenta con fumo!', say[:FieldAbility, false, 1, 1]
      assert_equal 'Il Pippo nemico guadagna slancio sul ghiaccio!', say[:IcySpeed, false, 1, 1]
      assert_nil RetrodexRejuv.stat_cause(who, nil, 'Attacco', true, 1, 1, nil)
      assert_nil RetrodexRejuv.stat_cause(who, :Other, 'Attacco', true, 1, 1, nil)
      { 'La coda di Il Pippo selvatico cade!' => 'La coda del Pippo selvatico cade!',
        "Un dono a il Gran Pippo nemico!" => 'Un dono al Gran Pippo nemico!',
        'Nina guarda Il Pippo alleato!' => 'Nina guarda il Pippo alleato!',
        'Colpo! Il Pippo nemico cade!' => 'Colpo! Il Pippo nemico cade!',
        'Il Pippo nemico cade!' => 'Il Pippo nemico cade!',
        'La casa di Ilario!' => 'La casa di Ilario!' }.each { |was, now| assert_equal now, RetrodexRejuv.joined(was) }
    end
    RetrodexRejuv.stub(:italian?, false) do
      assert_nil RetrodexRejuv.stat_cause(who, :CrowdBoo, 'Attack', true, 1, 1, nil)
      assert_equal 'di Il Pippo nemico', RetrodexRejuv.joined('di Il Pippo nemico')
    end
    out = RetrodexSource.apply("  def pbHandleMessage(msg, color, log)\n    x\n", RetrodexRejuv::MESSAGE, 'test')
    assert_includes out, 'msg = RetrodexRejuv.joined(msg)'
  end

  # A sentence of the patch is put right only when it is the one we know.
  def test_rejuv_right
    words = RetrodexRejuvWords
    words::FIXES.each_value { |was, now| assert_match(/\A[0-9a-z]{13}\z/, was); assert_includes now, '{1}' }
    fixes = { words.code('{1} and {2}') => [words.code('{1} con {2}'), '{2} ~e8 con {1}'] }
    before = words::FIXES
    words.send(:remove_const, :FIXES)
    words.const_set(:FIXES, fixes)
    RetrodexRejuv.stub(:italian?, true) do
      assert_equal "{2} \u00e8 con {1}", words.right('{1} and {2}', '{1} con {2}')
      assert_equal '{1} insieme a {2}', words.right('{1} and {2}', '{1} insieme a {2}')
      assert_equal 'casa', words.right('home', "c\u0430sa")
    end
    RetrodexRejuv.stub(:italian?, false) { assert_equal '{1} con {2}', words.right('{1} and {2}', '{1} con {2}') }
  ensure
    words.send(:remove_const, :FIXES)
    words.const_set(:FIXES, before)
  end

  # The documents in Italian: each page has the code of its pictures and only
  # steps that are known; what a step asks of another page is there.
  def test_rejuv_pages
    pages = RetrodexRejuvPages.pages
    assert_operator pages.length, :>, 80
    kinds = %w[ink fill paint rows cols melt cover base card tilt at use A E N]
    pages.each do |name, (codes, steps)|
      refute_empty steps, name
      steps.each do |line|
        kind = line[/\A\w+/]
        assert_includes kinds, kind, "#{name}: #{line[0, 20]}"
        assert pages.key?(line.split(' ')[1]), name if kind == 'use'
        assert_includes line, '|', name if %w[card tilt A E N].include?(kind)
      end
      next if codes.any? { |c| c =~ /\A[0-9a-z]+\z/ }
      assert pages.any? { |_n, (_c, other)| other.include?("use #{name}") }, "#{name}: no picture"
    end
    refute RetrodexRejuvWords::PAGES.match?(/[^\x00-\x7e]/)
  end

  # A picture that is not the one known, or a game in English, is left alone.
  def test_rejuv_pages_leave_other_pictures
    name = RetrodexRejuvPages.pages.keys.first
    picture = Object.new
    RetrodexRejuvTitles.stub(:code, 'other') do
      RetrodexRejuv.stub(:italian?, true) { assert_nil RetrodexRejuvPages.draw(picture, name) }
    end
    RetrodexRejuv.stub(:italian?, false) { assert_nil RetrodexRejuvPages.draw(picture, name) }
  end

  # Rejuvenation's getItemName takes named values: they reach it as they are.
  def test_item_name_with_named_values
    Object.class_eval { def getItemName(item, article = nil, plural: false, color: false) [item, article, plural, color] end; private :getItemName }
    RetrodexItemPairs.wrap_name
    assert_equal [:POTION, :a, false, true], send(:getItemName, :POTION, :a, color: true)
    assert_equal [:POTION, nil, true, false], send(:getItemName, [:POTION, 3], plural: true)
    assert_equal [:POTION, nil, false, false], send(:getItemName, :POTION)
  ensure
    Object.class_eval do
      remove_method :getItemName rescue nil
      remove_method :retrodex_item_name rescue nil
    end
  end

  def test_xenoverse_select_sorts_bag
    code = "\t\t\tif Input.trigger?(Input::ALT) && @curPocket.length>1 && !@switching\r\n"
    out = RetrodexSource.apply(code, RetrodexXeno::BAG_SORT, "t")
    assert_includes out, "if (Input.trigger?(Input::ALT) || Input.trigger?(Input::X)) && @curPocket"
  end

  # Scripts loaded from files (Reborn, Xenoverse .rb and Scripts.xvd) get the
  # same Essentials fixes (Xenoverse: PC > Item Storage > Exit, only A worked).
  def test_essentials_fixes_on_script_files
    src = "def Kernel.pbDisposeMessageWindow(w)\r\nend\r\n" \
          "def Kernel.pbShowCommandsWithHelp(msgwindow,commands,help)\r\n  if !msgwindow\r\n    msgwin.dispose\r\n  end\r\nend\r\n"
    out = RetrodexSource.patched("Data/Scripts/045_Messages.rb", src)
    assert_includes out, "Kernel.pbDisposeMessageWindow(msgwin)\r\n"
    assert_equal src, RetrodexSource.patched("Data/Other/045_Messages.txt", src)
    require "zlib"
    pack = ->(code) { Zlib::Deflate.deflate([code.b].pack("m")) }
    data = RetrodexXeno.fix_xvd([[44, "Messages", pack.call(src)]])
    assert_includes Zlib::Inflate.inflate(data[0][2]).unpack1("m"), "Kernel.pbDisposeMessageWindow(msgwin)"
  end

  # Xenoverse's new bag forced its own scene on the PC's Item Storage:
  # Withdraw and Toss stopped the game (pockets for PCItemStorage).
  # Online lobby (map 656): String keys of a Hash are frozen, gsub! on them
  # raised FrozenError in Ruby 3 even without a change.
  def test_xenoverse_post_data_with_frozen_keys
    src = "def post(postdata)\r\n    body = postdata.map { |key, value|\r\n      keyString   = key.to_s\r\n      valueString = value.to_s\r\n" \
          "      keyString.gsub!(/[^a-zA-Z0-9_\\.\\-]/n) { |s| sprintf('%%%02x', s[0]) }\r\n" \
          "      valueString.gsub!(/[^a-zA-Z0-9_\\.\\-]/n) { |s| sprintf('%%%02x', s[0]) }\r\n" \
          "      next \"\#{keyString}=\#{valueString}\"\r\n    }.join('&')\r\nend\r\n"
    assert_raises(FrozenError) { eval(src.gsub("def post", "def rdx_post_old")); rdx_post_old({ "UID" => "abc" }) }
    out = RetrodexSource.apply(src, RetrodexXeno::POST_DATA, "test")
    eval(out.gsub("def post", "def rdx_post_new"))
    assert_equal "UID=abc&type=x", rdx_post_new({ "UID" => "abc", "type" => "x" })
  end

  def test_xenoverse_failed_online_request_answers_empty
    eval("def pbHttpRequest(host, request, filename = nil, depth = 0) nil.size end\nclass Socket; def connect(a) a.size end; end", TOPLEVEL_BINDING)
    out = RetrodexSource.apply("x = 1\n", [], "test") + RetrodexXeno::HTTP_REQUEST
    eval(out, TOPLEVEL_BINDING)
    assert_equal "", pbHttpRequest("host", "GET / HTTP/1.1")
    eval(RetrodexXeno::HTTP_REQUEST, TOPLEVEL_BINDING)
    assert_equal "", pbHttpRequest("host", "GET"), "added twice: still once"
    assert_raises(Errno::ECONNREFUSED) { Socket.allocate.connect(nil) }
    assert_equal 3, Socket.allocate.connect("abc")
  end

  # PC key S (Input::Y) had no phone button: the phone Y (Input::Z) in the Box,
  # the menu's Mystery Gift, the dex and the options.
  def test_xenoverse_y_screens
    box = "\t\t\tif Input.trigger?(Input::Y) && (@selIndex>=0&& @selIndex<=15 ? a : b) #actions menu\r\n"
    code, = RetrodexXeno::Y_SCREENS['227_NewStorage.rb']
    out = RetrodexSource.apply(box, [[code, code.sub('Input.trigger?(Input::Y)', 'RetrodexXeno.y_button?')]], "test")
    assert_includes out, "if RetrodexXeno.y_button? && (@selIndex"
    RetrodexXeno::Y_SCREENS.each_value { |c, _| assert_includes c, "Input.trigger?(Input::Y)" }
  end

  def test_xenoverse_item_storage_keeps_its_scene
    bag = "class PokemonBagScreen\r\n\tdef initialize(scene,bag)\r\n\t\t@bag=bag\r\n\t\tif scene.is_a?(NewBagScreen)\r\n" \
          "\t\t\t@scene=scene\r\n\t\telse\r\n\t\t\t@scene=NewBagScreen.new\r\n\t\tend\r\n\tend\r\n\tattr_reader :scene\r\nend\r\n"
    out = RetrodexSource.apply(bag, RetrodexXeno::NEW_BAG, "test")
    m = Module.new
    m.module_eval("class NewBagScreen; end; class ItemStorageScene; end; class WithdrawItemScene < ItemStorageScene; end\n" + out.gsub("\r\n", "\n"))
    assert_instance_of m::WithdrawItemScene, m::PokemonBagScreen.new(m::WithdrawItemScene.new, nil).scene
    assert_instance_of m::NewBagScreen, m::PokemonBagScreen.new(Object.new, nil).scene
  end

  # Old Essentials names in events of Essentials 20/21 games (Re:Union Markets,
  # item balls, trades): they stopped the game with "Script error in event".
  def test_old_essentials_names_for_events
    RetrodexOldApi.instance_variable_set(:@installed, nil)
    RetrodexOldApi.watch
    eval(<<~'RUBY', TOPLEVEL_BINDING)
      class Player; def badge_count; 8; end; end
      module GameData; class Item; def self.exists?(id) [:POTION, :PARALYZEHEAL].include?(id) end; end; end
      def pbPokemonMart(stock, speech = nil) $mart = stock end
      class Pokemon; def initialize(species, level, owner = nil) @species = species; @level = level end; attr_reader :species, :level; end
      class Interpreter
        def execute_script(script) eval(script) end
      end
    RUBY
    $player = Player.new
    $bag = :the_bag
    i = Interpreter.new
    assert_equal true, i.execute_script("$player.numbadges>=8")
    assert_equal :RARECANDY, i.execute_script("PBItems::RARECANDY")
    assert_equal :KECLEON, i.execute_script("PokeBattle_Pokemon.new(PBSpecies::KECLEON, 5).species")
    assert_equal :the_bag, i.execute_script("$PokemonBag")
    assert_same $player, i.execute_script("$Trainer")
    assert_equal "MODEST", PBNatures.getName(:MODEST), "no GameData: the id"
    i.execute_script("pbPokemonMart([:POTION, :PARLYZHEAL, :NOSUCHITEM])")
    assert_equal [:POTION, :PARALYZEHEAL], $mart
    assert_equal :PARALYZEHEAL, PBItems::PARLYZHEAL
  ensure
    RetrodexOldApi.instance_variable_set(:@installed, nil)
  end

  def test_gsvitro_texts
    assert_equal "Si mantienes pulsado, o pulses el bot\u00f3n L, se saltan.", RetrodexGSVitro.fix_text("Si mantienes pulsado, o pulses la tecla Q, se saltan.")
    assert_equal "Hold or press the L button to skip.", RetrodexGSVitro.fix_text("Hold or press the Q key to skip.")
    assert_equal "Appuie sur le bouton L.", RetrodexGSVitro.fix_text("Appuie sur la touche Q.")
    assert_equal "Pulsa el bot\u00f3n B para detener", RetrodexGSVitro.fix_text("Pulsa el bot\u00f3n X para detener")
    assert_equal "Quick question", RetrodexGSVitro.fix_text("Quick question")
    assert_equal 5, RetrodexGSVitro.fix_text(5)
    assert_match RetrodexGSVitro::TITLE_PICTURE, "Graphics/Titles/pokestart_fr"
    refute_match RetrodexGSVitro::TITLE_PICTURE, "Graphics/Titles/start"
    assert_match RetrodexGSVitro::STRIP_PICTURE, "Graphics/Titles/start.png"
    assert_match RetrodexGSVitro::NAMING_PICTURE, "Graphics/Pictures/Naming/namingControls_en"
    assert_match RetrodexGSVitro::BAG_MARK0, "Graphics/Pictures/Bag/bagReg"
    assert_match RetrodexGSVitro::BAG_MARK1, "Graphics/Pictures/Bag/bagReg1.png"
  end

  # The game's Input methods take keyboard symbols; F5, F4 and Alt are
  # SELECT, L and Y on the phone, without calling the game's methods again.
  def test_gsvitro_buttons
    raw = RetrodexGSVitro::RAW
    eng = { trigger?: ->(b, *r) { [Input::X, Input::L, Input::Z].include?(b) }, press?: ->(b, *r) { false }, repeat?: ->(b, *r) { false } }
    RetrodexGSVitro.send(:remove_const, :RAW)
    RetrodexGSVitro.const_set(:RAW, eng)
    mod = Module.new do
      def self.trigger?(b) b == :F11 end
      def self.press?(b) false end
      def self.repeat?(b) false end
    end
    mod.singleton_class.prepend(RetrodexGSVitro::Buttons)
    assert mod.trigger?(:F5), "first registered item on SELECT"
    assert mod.trigger?(:F4), "second registered item on L"
    assert mod.trigger?(:F11), "other keyboard keys go to the game"
    refute mod.trigger?(:F3)
    refute mod.press?(Input::A)
  ensure
    RetrodexGSVitro.send(:remove_const, :RAW)
    RetrodexGSVitro.const_set(:RAW, raw)
  end


  # This Gym of Mine 4.2.3 (Essentials 18): the keyboard table reads the keys
  # the phone sends, X/START open the menu, B is held to run.
  def test_tgom_keys_menu_and_run
    keys = "    when Input::A;         return [0x5A,0x57,0x59,0x10] # Z, W, Y, Shift\n" \
           "    when Input::L;         return [0x41,0x51,0x21]      # A, Q, Page Up\n" \
           "    when Input::R;         return [0x53,0x22]           # S, Page Down\n" \
           "    when Input::F5;        return [0x46,0x74,0x09]      # F, F5, Tab\n"
    out = RetrodexSource.apply(keys, RetrodexTGOM::KEYS, "test")
    assert_includes out, "when Input::A;         return [0x5A]\n"
    assert_includes out, "when Input::L;         return [0x51]\n"
    assert_includes out, "when Input::R;         return [0x57]\n"
    assert_includes out, "when Input::F5;        return [0x41]\n"
    map = "      elsif Input.trigger?(Input::B)\n        unless $game_system.menu_disabled or $game_player.moving?\n          $game_temp.menu_calling = true\n" \
          "      elsif Input.trigger?(Input::A)\n        if $PokemonSystem.runstyle==1\n"
    out = RetrodexSource.apply(map, RetrodexTGOM::SCENE_MAP, "test")
    assert_includes out, "elsif Input.trigger?(Input::A)\n        unless $game_system.menu_disabled"
    assert_includes out, "elsif false\n        if $PokemonSystem.runstyle==1"
    run = "    input = ($PokemonSystem.runstyle==1) ? $PokemonGlobal.runtoggle : Input.press?(Input::A)\n"
    assert_equal "    input = Input.press?(Input::B)\n", RetrodexSource.apply(run, RetrodexTGOM::RUN, "test")
    menu = "      pbUpdateSceneMap\n      if Input.trigger?(Input::B)\n        pbPlayCloseMenuSE\n"
    assert_includes RetrodexSource.apply(menu, RetrodexTGOM::PAUSE_MENU, "test"), "Input.trigger?(Input::B) || Input.trigger?(Input::A)"
  end

  def test_tgom_options_and_text_entry
    opts = "    @PokemonOptions = [\n       EnumOption.new(_INTL(\"Running Key\"),[_INTL(\"Hold\"),_INTL(\"Toggle\")],\n" \
           "       EnumOption.new(_INTL(\"Text Entry\"),[_INTL(\"Cursor\"),_INTL(\"Keyboard\")],\n" \
           "       EnumOption.new(_INTL(\"Screen Size\"),[_INTL(\"S\")],\n       EnumOption.new(_INTL(\"Screen Border\"),[_INTL(\"Off\")],\n" \
           "    ]\n    @PokemonOptions = pbAddOnOptions(@PokemonOptions)\n"
    out = RetrodexSource.apply(opts, RetrodexTGOM::OPTIONS, "test")
    assert_equal 4, out.scan("RetrodexTGOM::Hidden.new").length
    assert_includes out, "@PokemonOptions = @PokemonOptions.reject { |o| o.nil? }"
    assert_nil RetrodexTGOM::Hidden.new("Running Key", [], proc {})
    entry = "  if ($PokemonSystem.textinput==1 rescue false)   # Keyboard\n"
    assert_equal "  if RetrodexControls.keyboard? && ($PokemonSystem.textinput==1 rescue false)   # Keyboard\n", RetrodexSource.apply(entry, RetrodexTGOM::TEXT_ENTRY, "test")
    ready = "    pbMessage(_INTL(\"An item in the Bag can be registered to this key for instant use.\"))\n"
    assert_includes RetrodexSource.apply(ready, RetrodexTGOM::READY, "test"), "RetrodexTGOM::EMPTY_READY"
  end


  # This Gym of Mine RankUp (Essentials 20.1): page up and down in lists
  # (JUMPUP on the A key, JUMPDOWN on S) answer to L/SELECT and R.
  def test_tgom_rankup_buttons_and_options
    mod = Module.new do
      def self.trigger?(b) b == Input::L || b == Input::R end
      def self.press?(b) false end
      def self.repeat?(b) b == Input::R end
      def self.release?(b) false end
    end
    mod.singleton_class.prepend(RetrodexTGOMRankUp::Buttons)
    assert mod.trigger?(Input::X), "JUMPUP on L"
    assert mod.trigger?(Input::Y), "JUMPDOWN on R"
    assert mod.repeat?(Input::Y)
    refute mod.repeat?(Input::X)
    refute mod.press?(Input::Y)
    opts = "  \"name\"        => _INTL(\"Text Entry\"),\n  \"order\"       => 110,\n" \
           "  \"name\"        => _INTL(\"Screen Size\"),\n  \"order\"       => 120,\n"
    out = RetrodexSource.apply(opts, RetrodexTGOMRankUp::OPTIONS, "test")
    assert_equal 2, out.scan("\"condition\"   => proc { next false },").length
    entry = "  if ($PokemonSystem.textinput == 1 rescue false)   # Keyboard\n"
    assert_equal "  if RetrodexControls.keyboard? && ($PokemonSystem.textinput == 1 rescue false)   # Keyboard\n", RetrodexSource.apply(entry, RetrodexTGOMRankUp::TEXT_ENTRY, "test")
  end


  # Essentials 20.x reads Graphics.delta and System.delta in microseconds;
  # this engine gives seconds. Both units give the same time.
  def test_frame_time_in_both_units
    src = "  def self.delta_s\n    return self.delta.to_f / 1_000_000\n  end\n" \
          "  t = System.delta\n  until (System.delta - t) >= 500_000\n"
    out = RetrodexDelta.fix(src)
    assert_includes out, "return RetrodexDelta.seconds(self.delta)"
    assert_equal 2, out.scan("RetrodexDelta.micro(System.delta)").length
    assert_nil RetrodexDelta.fix(out), "fixed only once"
    assert_nil RetrodexDelta.fix("x = 1\n")
    assert_in_delta 0.016, RetrodexDelta.seconds(0.016), 1e-9
    assert_in_delta 0.016, RetrodexDelta.seconds(16_000), 1e-9
    assert_equal 500_000, RetrodexDelta.micro(0.5)
    assert_equal 500_000, RetrodexDelta.micro(500_000)
  end

  # Scripts of Ruby 1.8: any byte could be in the text.
  def test_old_accented_letters_in_scripts
    old = "a = \"caf\xE9\"\n".b
    out = RetrodexScriptNames.fix_encoding(old)
    assert out.valid_encoding?
    assert_equal "a = \"café\"\n", out
    good = "a = \"café\"\n"
    assert_nil RetrodexScriptNames.fix_encoding(good)
    assert_equal good, RetrodexScriptNames.fix_encoding(good.b)
  end

  # Uranium.exe reads Uranium.ini and Uranium.rgssad; here they are Game.*.
  def test_game_with_another_program_name
    Dir.mktmpdir do |d|
      Dir.chdir(d) do
        File.write("Game.ini", "[Game]\nScripts=Data\\Scripts.rxdata\n")
        File.write("Uranium.ini", "[Game]\r\nScripts=Data\\Scripts.rxdata\r\n")
        File.write("desktop.ini", "[x]\n")
        assert_equal ["Uranium"], RetrodexScriptNames.program_names
      end
    end
    src = "a='.\\Uranium.ini'\nb=\"Uranium.rgssad\"\nc=\"Uranium.rxdata\"\nd='Pokemon Uranium.ini'\n"
    assert_equal "a='.\\Game.ini'\nb=\"Game.rgssad\"\nc=\"Uranium.rxdata\"\nd='Pokemon Uranium.ini'\n", RetrodexScriptNames.fix_names(src, ["Uranium"])
    assert_nil RetrodexScriptNames.fix_names("x = 1\n", ["Uranium"])
  end

  # The Italian translation's script, on letters instead of bytes: "l'està" is
  # cut after the apostrophe, "'è" too, and the script is no syntax error.
  def test_uranium_italian_apostrophes
    src = %q{WORDS = /([^' ]*'(?=[a-zA-Z0-9\xC3])|[^' ]+|'| +)/}
    assert_raises(SyntaxError) { eval(src) }
    out = RetrodexUranium.fix_draw_text(src)
    words = eval(out.sub("WORDS = ", ""))
    assert_equal ["l'", "estate", " ", "c'", "\u00e8", " ", "po", "'"], "l'estate c'\u00e8 po'".scan(words).flatten
    assert_nil RetrodexUranium.fix_draw_text("a = /'(?=[a-z])/")
  end

  # Reports 320 and 321: the engine's Sprite has a width, RPG Maker XP's does not,
  # and an icon that only wraps a Sprite never started its own.
  def test_uranium_mouse_over_the_menu_icons
    had = Object.const_defined?(:Sprite)
    Object.const_set(:Sprite, Class.new { def width; raise "disposed sprite"; end; alias height width }) unless had
    icon = Class.new(Sprite) { def initialize; end }.new
    preview = Class.new(Sprite) { def initialize; end; def width; 7; end; def height; 9; end }.new
    code = "    if object.is_a?(Sprite)\n      w, h = 1, 2\n      w = (object.width) if object.respond_to?(:width)\n      h = (object.height) if object.respond_to?(:height)\n" \
           "    elsif object.is_a?(Viewport)\n    end\n    [w, h]\n"
    ask = ->(src, it) { eval("->(object) {\n#{src}}").call(it) }
    assert_raises(RuntimeError) { ask.call(code, icon) } unless had
    RetrodexUranium::MOUSE.each { |from, to| assert_includes code, from; code = code.sub(from) { to } }
    assert_equal [1, 2], ask.call(code, icon)
    assert_equal [7, 9], ask.call(code, preview)
  ensure
    Object.send(:remove_const, :Sprite) unless had
  end

  def test_uranium_events
    cmd = ->(code, *params) { RPG::EventCommand.new(code, 0, params) }
    list = [cmd.(102, ["Adventure", "Controls", "Reconfigure Controls", "No Info Needed"], 4),
            cmd.(402, 0, "Adventure"), cmd.(0), cmd.(402, 1, "Controls"), cmd.(0),
            cmd.(402, 2, "Reconfigure Controls"), cmd.(355, "x"), cmd.(0), cmd.(402, 3, "No Info Needed"), cmd.(0), cmd.(404)]
    RetrodexUranium.fix_intro(list)
    assert_equal [["Adventure", "Controls", "No Info Needed"], 3], list[0].parameters
    assert_equal [0, 1, 2], list.select { |c| c.code == 402 }.map { |c| c.parameters[0] }
    assert_equal 8, list.length
    RetrodexUranium.fix_intro(list)
    assert_equal 8, list.length, "only once"
    list = [cmd.(111, 11, 11), cmd.(111, 11, 13), cmd.(101, "Hold Z when you press the Action button to mark a "), cmd.(101, "Hold it")]
    RetrodexUranium.fix_list(list)
    assert_equal [11, 12], list[0].parameters
    assert_equal [11, 13], list[1].parameters
    assert_equal "Hold Z when you press the Action button to mark a ", list[2].parameters[0], "looked up by these words"
    assert_equal "Hold it", list[3].parameters[0]
  end

  # Looked up by the English words, the letter is changed in the translation.
  def test_uranium_keys_in_every_language
    flag = "Hold Z when you press the Action button to mark a tile with a flag."
    run = '"To run, hold Z. You can toggle auto-run in the Menu."'
    texts = {
      flag => "Tieni premuto Z mentre premi il tasto Azione per contrassegnare una casella con una bandierina.",
      run => '"Tieni premuto Z per correre. Puoi attivare la corsa automatica dal menu."',
      "Choose a card, or check opponent with Z." => "Scegli una carta o premi Z per vedere l'avversario.",
      "Z is a letter." => "Z \u00e8 una lettera.",
    }
    mt = Module.new
    mt.define_singleton_method(:getFromHash) { |_, s| texts.fetch(s, s) }
    mt.define_singleton_method(:getFromMapHash) { |_, s| texts.fetch(s, s) }
    mt.singleton_class.prepend(RetrodexKeyTexts::Lookup)
    assert_equal texts[flag], mt.getFromMapHash(0, flag), "other games: nothing changes"
    RetrodexKeyTexts.instance_variable_set(:@moved, RetrodexKeyTexts::MOVED.values.flatten(1))
    assert_equal "Tieni premuto B mentre premi A per contrassegnare una casella con una bandierina.", mt.getFromMapHash(0, flag)
    assert_equal '"Tieni premuto B per correre. Puoi attivare la corsa automatica dal menu."', mt.getFromMapHash(49, run)
    assert_equal "Scegli una carta o premi X per vedere l'avversario.", mt.getFromHash(1, "Choose a card, or check opponent with Z.")
    assert_equal texts["Z is a letter."], mt.getFromHash(1, "Z is a letter.")
    texts.clear
    assert_equal "Hold B when you press A to mark a tile with a flag.", mt.getFromMapHash(0, flag), "the original"
    $RETRODEX_DESKTOP = true
    b, a = RetrodexControls.label("B"), RetrodexControls.label("A")
    refute_equal "B", b
    assert_equal "Hold #{b} when you press #{a} to mark a tile with a flag.", mt.getFromMapHash(0, flag), "a keyboard"
  ensure
    $RETRODEX_DESKTOP = nil
    RetrodexKeyTexts.instance_variable_set(:@moved, nil)
  end

  # The key to run was Shift, and Retrodex runs with B on a PC too.
  def test_rejuv_keys_on_phone_and_pc
    sign = "Press the [Shift] button to run!"
    texts = { sign => "Premi il tasto [Shift] per correre!" }
    mt = Module.new
    mt.define_singleton_method(:getFromMapHash) { |_, s| texts.fetch(s, s) }
    mt.singleton_class.prepend(RetrodexKeyTexts::Lookup)
    assert_equal texts[sign], mt.getFromMapHash(0, sign), "other games: nothing changes"
    RetrodexKeyTexts.instance_variable_set(:@any, nil)
    RetrodexKeyTexts.instance_variable_set(:@table, RetrodexKeyTexts::GAMES["RetrodexRejuv"])
    RetrodexKeyTexts.instance_variable_set(:@moved, RetrodexKeyTexts::MOVED["RetrodexRejuv"])
    assert_equal "Premi il tasto [B] per correre!", mt.getFromMapHash(0, sign)
    assert_equal "Shift is not a button here.", mt.getFromMapHash(0, "Shift is not a button here.")
    f = ->(t) { RetrodexKeyTexts.fix(t) }
    assert_equal "Look at any time from the menu.", f.("Look at any time by pressing F11.")
    assert_equal "Guarda in qualsiasi momento dal menu.", f.("Guarda in qualsiasi momento premendo F11.")
    assert_equal "Press B to cancel, or A to confirm.", f.("Press ESC to cancel, or ENTER to confirm.")
    assert_equal "Premi B per annullare, o A per confermare.", f.("Premi ESC per annullare, o ENTER per confermare.")
    texts.clear
    assert_equal "Press the [B] button to run!", mt.getFromMapHash(0, sign), "the original"
    $RETRODEX_DESKTOP = true
    assert_equal "Press the [#{RetrodexControls.label("B")}] button to run!", mt.getFromMapHash(0, sign), "a keyboard"
    assert_equal "Look at any time by pressing F11.", f.("Look at any time by pressing F11."), "a keyboard has it"
  ensure
    $RETRODEX_DESKTOP = nil
    %i[@moved @table @any].each { |v| RetrodexKeyTexts.instance_variable_set(v, nil) }
  end

  def test_uranium_translated_pictures
    ["Graphics/Titles/Start", "Graphics/Translations/Italian/Start_it", "Graphics/Pictures/../Translations/French/Start_fr.png"].each { |f| assert_match RetrodexUranium::TITLE_PICTURE, f }
    ["Graphics/Titles/Start2", "Graphics/Translations/Italian/Startup_it", "Graphics/Pictures/Start"].each { |f| refute_match RetrodexUranium::TITLE_PICTURE, f }
  end

  # exit! alone gave status 1, which the app reports as a crash.
  def test_a_game_that_closes_itself_ends_well
    ended = []
    base = Class.new { define_method(:exit!) { |status = false| ended << status } }
    game = Class.new(base) { include RetrodexExit }
    game.prepend(RetrodexExit)
    game.new.exit!
    game.new.exit!(3)
    assert_equal [true, 3], ended
    assert Process.singleton_class.ancestors.first == RetrodexExit
  end

  # exit goes back to the Library without a word: stderr says where, for the
  # report of a game that closes itself on screen (ErrorReports.gameEnded).
  def test_a_game_that_calls_exit_says_where
    ended = []
    base = Class.new do
      define_method(:exit) { |status = true| ended << status }
      define_method(:exit!) { |status = true| ended << status }
    end
    game = Class.new(base)
    game.prepend(RetrodexExit)
    old = $stderr
    $stderr = StringIO.new
    begin
      game.new.exit
      game.new.exit!(false)
      told = $stderr.string
    ensure
      $stderr = old
    end
    assert_equal [true, false], ended
    assert_match(/\[Retrodex\] the game closed itself \(exit\) at .*retrodex_games_test/, told)
    assert_includes told, '[Retrodex] the game closed itself (exit!) at'
    assert Kernel.singleton_class.ancestors.first == RetrodexExit
  end

  def test_anil_changes
    map = "      elsif Input.trigger?(Input::BACK)\n        if !$game_system.menu_disabled && !$game_player.moving?\n"
    assert_includes RetrodexSource.apply(map, RetrodexAnil::SCENE_MAP, "test"), "Input.trigger?(Input::ACTION)"
    turbo = "        if !@boton_turbo\n          @boton_turbo = Sprite.new\n        elsif @boton_turbo\n          x\n"
    out = RetrodexSource.apply(turbo, RetrodexAnil::TURBO, "test")
    assert_includes out, "elsif @boton_turbo && @retrodex_speed != $GameSpeed"
    vsync = "  \"parameters\"  => [_INTL(\"Sí\"), _INTL(\"No\")],\n  \"condition\"   => proc { next !$joiplay },\n"
    assert_includes RetrodexSource.apply(vsync, [RetrodexAnil::OPTIONS[2]], "test"), "proc { next false }"
    refute RetrodexAnil.game?
  end

  # Report 227: the lines of the Italian version around the fossil's choice.
  ANIL_WIDE = <<~'RUBY'
    [:pbChooseItem, :pbChooseFossil].each do |m|
      next if !Object.private_method_defined?(m) && !Object.method_defined?(m)
      Object.send(:alias_method, :"anil_wide_#{m}", m)
      Object.send(:define_method, m) do |*args, &block|
        AnilWide.narrow_while { send(:"anil_wide_#{m}", *args, &block) }
      end
      Object.send(:private, m)
    end
  RUBY
  ANIL_GAME = <<~'RUBY'
    module AnilWide; def self.narrow_while; yield; end; end
    def pbChooseItem(var = 0, *args) = [var, args]
    def pbChooseFossil(var: 0, exclude: []) = [var, exclude]
  RUBY

  def test_anil_fossil_keeps_its_named_arguments
    require "zlib"
    run = lambda do |src|
      calls = "p((pbChooseFossil(var: 9, exclude: [:OLDAMBER]) rescue $!.message), pbChooseFossil, pbChooseItem(3, 4))"
      IO.popen([RbConfig.ruby, "-"], "r+") { |io| io.write(ANIL_GAME + src + calls); io.close_write; io.read }
    end
    assert_includes run.(ANIL_WIDE), "wrong number of arguments (given 1, expected 0)"
    ["\n", "\r\n"].each do |eol|
      data = [["[ANIL IT] Atmosfera", {}, [["005_Wide.rb", Zlib::Deflate.deflate(ANIL_WIDE.gsub("\n", eol))]]]]
      RetrodexSource.patch_plugins(data, RetrodexAnil::PLUGINS)
      out = Zlib::Inflate.inflate(data[0][2][0][1]).force_encoding("UTF-8")
      assert_equal "[9, [:OLDAMBER]]\n[0, []]\n[3, [4]]\n", run.(out)
    end
  end

  def test_anil_events
    cmd = ->(code, *params) { RPG::EventCommand.new(code, 0, params) }
    page = Struct.new(:list); ev = Struct.new(:pages); map = Struct.new(:events)
    on = ->(list) { map.new({ 1 => ev.new([page.new(list)]) }) }
    list = [cmd.(101, "a"), cmd.(231, 1), cmd.(101, "Es recomendable"), cmd.(401, "la opci\u00f3n VSYNC"), cmd.(235, 1), cmd.(101, "b"), cmd.(0)]
    RetrodexAnil.no_vsync_notice(on.(list))
    assert_equal [["a"], ["b"], []], list.map(&:parameters)
  end

  # OneShot: The Pancake Episode. The scripts are made up, with the lines of the
  # game that the preload changes.
  ONESHOT = {
    "Game_Oneshot" => "class Game_Oneshot; end\n",
    "SaveLoad" => <<~'RUBY',
      SAVE_FILE_NAME = Oneshot::SAVE_PATH + '/save.dat'
      PERMA_FLAGS_NAME = Oneshot::SAVE_PATH + '/p-settings.dat'
      def save
        if ($game_variables[3] == 0) #don't save if intro variable isn't set
          return
        end
        write_save(SAVE_FILE_NAME)
      end
      def write_save(filename)
        if ($game_variables[3] == 0) #don't save if intro variable isn't set
          return
        end
        File.open(filename, 'wb') do |file|
          # Wrire frame count for measuring play time
          Marshal.dump("x" * 40, file)
          Marshal.dump($game_oneshot, file)
          Marshal.dump($game_temp.footstep_sfx , file)
        end
      end

      def write_perma_flags(filename)
      end
      def load(filename)
        ($oneshot_loaded ||= []) << File.basename(filename)
        raise TypeError unless File.size(filename) > 9
      end
      def real_load
        for i in 1..6
      \t    if !File.exists?(Oneshot::SAVE_PATH + "/save_backups/save" + (i).to_s + ".bk")
            $oneshot_loaded << "All save backups corrupt!  Deleting corrupt save and shutting down."
      \t\t  File.delete(SAVE_FILE_NAME)
            break
          end
          begin
            load(Oneshot::SAVE_PATH + "/save_backups/save" + (i).to_s + ".bk")
            break
          rescue TypeError
          end
        end
      end
      def load_perma_flags
        for i in 1..6
      \t    if !File.exists?(Oneshot::SAVE_PATH + "/save_backups/p-settings" + (i).to_s + ".bk")
            break
          end
        end
      end
      def save_exists
        return FileTest.exist?(SAVE_FILE_NAME)
      end
      def quit_game_no_save
        $scene = nil
      end
    RUBY
    "Main" => "here = 1\n($oneshot_runs ||= []) << [self.to_s, binding.local_variables.include?(:other)]\nother = 2\n",
  }.transform_values { |code| code.gsub("\\t", "\t") }

  ONESHOT_GAME = Class.new
  Object.const_set(:RetrodexTestOneShotGame, ONESHOT_GAME)

  def with_oneshot_scripts(scripts = ONESHOT, listed: "")
    require "zlib"
    old = $RGSS_SCRIPTS
    Dir.mktmpdir do |dir|
      file = File.join(dir, "xScripts.rxdata")
      IO.binwrite(file, Marshal.dump(scripts.map { |name, code| [0, name, Zlib::Deflate.deflate(code)] }))
      $RGSS_SCRIPTS = [[0, "", "", listed]]
      yield file, dir
    end
  ensure
    $RGSS_SCRIPTS = old
    RetrodexHiddenScripts.instance_variable_set(:@active, false)
  end

  def test_hidden_scripts_take_the_place_of_the_empty_one
    with_oneshot_scripts do |file, _|
      list = $RGSS_SCRIPTS
      RetrodexHiddenScripts.run(file)
      assert_same list, $RGSS_SCRIPTS
      assert_equal ["Retrodex loader", *ONESHOT.keys], list.map { |s| s[1] }
      assert_equal ONESHOT["Main"], list[-1][3]
      assert_equal Encoding::UTF_8, list[-1][3].encoding
      assert RetrodexOneShot.game?
      # The engine runs the first one; after a reset, again.
      list.replace([list[0], list[-1]])
      $oneshot_runs = nil
      2.times { eval(list[0][3]) }
      assert_equal %w[main main], $oneshot_runs.map(&:first)
      refute TOPLEVEL_BINDING.local_variable_defined?(:other)
    end
  end

  def test_hidden_scripts_errors_name_the_script
    with_oneshot_scripts({ "Broken" => "\n\nraise IOError, 'x'\n" }) do |file, _|
      RetrodexHiddenScripts.run(file)
      error = assert_raises(IOError) { eval($RGSS_SCRIPTS[0][3]) }
      assert_equal "000:Broken:3", error.backtrace[0][/\A000:Broken:\d+/]
      refute RetrodexOneShot.game?
    end
  end

  # iPhone: one Ruby for all the games, which does not end with this one.
  def test_hidden_scripts_run_at_exit_where_ruby_goes_on
    old = Kernel.instance_method(:at_exit)
    $oneshot_closed = []
    code = "at_exit { $oneshot_closed << :first }\nat_exit { $oneshot_closed << :broken; raise IOError }\nat_exit { $oneshot_closed << :last }\nraise SystemExit\n"
    with_oneshot_scripts({ "Main" => code }) do |file, _|
      RetrodexHiddenScripts.run(file)
      RetrodexHiddenScripts.stub(:one_ruby?, true) do
        assert_raises(SystemExit) { eval($RGSS_SCRIPTS[0][3]) }
      end
      assert_equal %i[last broken first], $oneshot_closed
    end
  ensure
    Kernel.send(:define_method, :at_exit, old)
    Kernel.send(:private, :at_exit)
    $oneshot_closed = nil
  end

  def test_a_normal_game_keeps_its_scripts
    with_oneshot_scripts(listed: "class Game_Temp; end") do |file, dir|
      before = Marshal.dump($RGSS_SCRIPTS)
      RetrodexHiddenScripts.run(file)
      $RGSS_SCRIPTS[0][3] = ""
      RetrodexHiddenScripts.run(File.join(dir, "none.rxdata"))
      $RGSS_SCRIPTS[0][3] = "class Game_Temp; end"
      assert_equal before, Marshal.dump($RGSS_SCRIPTS)
      refute RetrodexHiddenScripts.active?
      refute RetrodexOneShot.game?
      RetrodexOneShot.run
      refute Object.const_defined?(:Oneshot)
    end
  end

  def test_oneshot_damaged_saves
    code = RetrodexSource.apply(ONESHOT["SaveLoad"], RetrodexOneShot::SAVES, "test")
    Dir.mktmpdir do |dir|
      place = Module.new { const_set(:SAVE_PATH, dir) }
      main = Object.new
      main.singleton_class.const_set(:Oneshot, place)
      main.singleton_class.class_eval(code)
      Dir.mkdir(File.join(dir, "save_backups"))
      File.write(File.join(dir, "save.rxdata"), "half")
      # The second is missing: the app was closed while the game moved them.
      { 1 => "half", 3 => "half", 4 => "a good copy" }.each { |i, text| File.write(File.join(dir, "save_backups/save#{i}.bk"), text) }
      $oneshot_loaded = []
      main.real_load
      assert_equal %w[save1.bk save3.bk save4.bk], $oneshot_loaded
      assert File.exist?(File.join(dir, "save.rxdata"))
      File.write(File.join(dir, "save_backups/save4.bk"), "half")
      main.real_load
      assert_match(/put aside/, $oneshot_loaded.last)
      assert_equal "half", File.read(File.join(dir, "save.rxdata.damaged"))
      refute File.exist?(File.join(dir, "save.rxdata"))
    end
  ensure
    $oneshot_loaded = nil
  end

  def test_oneshot_saves
    code = RetrodexSource.apply(ONESHOT["SaveLoad"], RetrodexOneShot::SAVES, "test")
    refute_includes code, "game_variables[3]"
    assert_includes code, "SAVE_FILE_NAME + '.damaged'"
    Dir.mktmpdir do |dir|
      place = Module.new { const_set(:SAVE_PATH, dir) }
      main = Object.new
      main.singleton_class.const_set(:Oneshot, place)
      main.singleton_class.class_eval(code)
      file = File.join(dir, "save.rxdata")
      map = Struct.new(:map_id).new(1)
      $game_map, $data_system = map, Struct.new(:start_map_id).new(1)
      $game_temp, $game_oneshot = Struct.new(:footstep_sfx).new(nil), ONESHOT_GAME.new
      main.save
      refute File.exist?(file), "nothing to keep before the end of the introduction"
      map.map_id = 53
      main.save
      assert main.save_exists
      main.quit_game_no_save
      assert File.exist?(file), "the cloud must see that the story ended"
      refute main.save_exists
      main.save
      assert main.save_exists
      # The number of the playthrough: kept by this one, another for a new game.
      read = lambda { File.open(file, 'rb') { |f| Array.new(4) { Marshal.load(f) }.tap { assert f.eof? } } }
      _, game, _, trainer = read.call
      id = trainer.instance_variable_get(:@id)
      assert_kind_of RetrodexOneShot::Trainer, trainer
      assert_includes 1..0xfffffffe, id
      $game_oneshot = game
      main.save
      assert_equal id, read.call.last.instance_variable_get(:@id)
      $game_oneshot = ONESHOT_GAME.new
      main.save
      refute_equal id, read.call.last.instance_variable_get(:@id)
    end
  ensure
    $game_map = $data_system = nil
  end

  def test_oneshot_saves_when_an_event_ends
    map = Class.new
    Object.const_set(:Scene_Map, map)
    running = false
    interpreter = Object.new
    interpreter.define_singleton_method(:running?) { running }
    $game_system = Struct.new(:map_interpreter).new(interpreter)
    $game_temp = Struct.new(:player_transferring).new(false)
    $scene = map.new
    saved = 0
    TOPLEVEL_BINDING.receiver.define_singleton_method(:save) { saved += 1 }
    [false, false, true, true, false, false, true, false].each { |r| running = r; RetrodexOneShot.autosave }
    assert_equal 2, saved
    TOPLEVEL_BINDING.receiver.define_singleton_method(:save) { raise Errno::ENOSPC }
    [true, false].each { |r| running = r; RetrodexOneShot.autosave }
    [true].each { |r| running = r; RetrodexOneShot.autosave }
    $scene = nil
    running = false
    RetrodexOneShot.autosave
    assert_equal 2, saved, "not when the game is closing"
  ensure
    TOPLEVEL_BINDING.receiver.singleton_class.send(:remove_method, :save) rescue nil
    Object.send(:remove_const, :Scene_Map)
    $game_system = $game_temp = $scene = nil
  end

  def test_oneshot_buttons
    pad = Module.new { const_set(:A, 1); const_set(:B, 2); const_set(:C, 3); const_set(:X, 4); const_set(:Z, 6) }
    RetrodexOneShot.add_input(pad)
    assert_equal [3, 2, 1, 6, 2, 4], %i[ACTION CANCEL MENU ITEMS RUN DEACTIVATE].map { |n| pad.const_get(n) }
    refute pad.quit?
    assert_equal %w[en es fr it], RetrodexOneShot::ROWS.keys.sort
    assert_equal [7], RetrodexOneShot::ROWS.values.map(&:length).uniq
    %w[Graphics/Pictures/instruction1 Graphics/Pictures/zh_CN/instruction1.png].each { |f| assert_match RetrodexOneShot::CONTROLS_PICTURE, f }
    refute_match RetrodexOneShot::CONTROLS_PICTURE, "Graphics/Pictures/instruction2"
  end

  def test_oneshot_language
    { "it" => "en", "en" => "en", "es" => "es", "zh" => "zh_CN", "de" => "en", nil => "en" }.each do |app, game|
      $RETRODEX_LANG = app
      assert_equal game, RetrodexOneShot.language
    end
  ensure
    $RETRODEX_LANG = nil
  end

  def test_oneshot_volumes
    audio = Module.new do
      class << self
        attr_reader :log
        %i[me_play bgs_play se_play bgs_stop bgs_fade bgm_set_volume].each { |m| define_method(m) { |*a| (@log ||= []) << [m, *a] } }
      end
    end
    RetrodexOneShot::Volume.add(audio)
    assert_equal [100, 100], [audio.bgm_volume, audio.sfx_volume]
    audio.se_play("a")
    audio.sfx_volume = 50
    audio.bgm_volume = 130
    audio.bgm_volume -= 71
    audio.se_play("a", 80, 90)
    audio.me_play("b", 80, 100)
    audio.bgs_play("c", 100, 100)
    audio.sfx_volume = -5
    audio.bgs_stop
    audio.sfx_volume = 10
    assert_equal [29, 10], [audio.bgm_volume, audio.sfx_volume]
    assert_equal [[:se_play, "a", 100], [:bgm_set_volume, 100], [:bgm_set_volume, 29], [:se_play, "a", 40, 90], [:me_play, "b", 23, 100],
                  [:bgs_play, "c", 50, 100], [:bgs_play, "c", 0, 100], [:bgs_stop]], audio.log
  end

  def test_oneshot_translated_texts
    bitmap = Class.new do
      attr_reader :log
      def draw_text(*a) = @log = a
      def text_size(text) = text
    end
    text = Class.new { def to_str = "Salir" }.new
    RetrodexOneShot.add_texts(bitmap)
    b = bitmap.new
    b.draw_text(1, 2, 3, 4, text, 1)
    assert_equal [1, 2, 3, 4, "Salir", 1], b.log
    b.draw_text(:rect, "Exit")
    assert_equal [:rect, "Exit"], b.log
    assert_equal "Salir", b.text_size(text)
  end

  # iPhone: the next start finds the same classes, with the engine's own methods
  # put back. Also when they are not, nothing calls itself forever.
  def test_oneshot_second_start_in_the_same_ruby
    log = []
    audio = Module.new
    bitmap = Class.new
    engine = lambda do
      %i[me_play bgs_play se_play bgs_stop bgs_fade bgm_set_volume].each { |m| audio.define_singleton_method(m) { |*a| log << [m, *a] } }
      %i[draw_text text_size].each { |m| bitmap.define_method(m) { |*a| log << a } }
    end
    text = Class.new { def to_str = "Salir" }.new
    [true, true, false].each do |put_back|
      engine.call if put_back
      RetrodexOneShot::Volume.add(audio)
      RetrodexOneShot.add_texts(bitmap)
      assert_equal 100, audio.sfx_volume
      audio.sfx_volume = 50
      log.clear
      audio.se_play("a", 80)
      bitmap.new.draw_text(1, text)
      assert_equal [1, "Salir"], log.pop
      assert_equal [[:se_play, "a", 40]], log if put_back
      audio.sfx_volume = 100
    end
  end

  def test_oneshot_settings
    lines = ["ITEM_SPACING * i", "if @visible == false", RetrodexOneShot::NAME, RetrodexOneShot::NAME,
             "@index = (@index - 1) % @data.size", "@index = (@index + 1) % @data.size"].join("\n")
    out = RetrodexSource.apply(lines, RetrodexOneShot::SETTINGS, "test")
    refute_includes out, ", @data[i])"
    assert_equal [0, 1, 3, 4, 5, 6, 7, 0], 7.times.reduce([0]) { |a, _| a << RetrodexOneShot.step(a[-1], 1, 9) }
    assert_equal 7, RetrodexOneShot.step(0, -1, 9)
    assert_equal [0, 1, 2, 3, 4, 5, 6], [0, 1, 3, 4, 5, 6, 7].map { |i| RetrodexOneShot.row(i) }
    assert_equal "Skip Text (R)", RetrodexOneShot.setting("Skip Text (R)")
  end

  # Pokemon Void: R is the page down and the battle's Scan (raw key S).
  def test_void_buttons
    pad = Module.new do
      def self.down=(k) @down = k end
      %i[trigger? press? repeat? release? triggerex? pressex? repeatex?].each { |m| define_singleton_method(m) { |b, *_| @down == b } }
    end
    2.times { RetrodexVoid.add_buttons(pad) }
    pad.down = Input::R
    assert pad.trigger?(Input::Y)
    pad.down = :W
    assert pad.triggerex?(:S)
    assert pad.pressex?(:S)
    assert pad.triggerex?(:W)
    refute pad.triggerex?(:D)
    pad.down = :S
    assert pad.triggerex?(:S)
    refute pad.triggerex?(:W)
  end

  def test_void_texts
    line = {
      'Void: help pages' => ['x = "press <a>USE</a> to see its quests. Press <a>USE</a> when a fish. MASH USE to pull the marker up. press <a>Z</a> to arm Sync-Tune <g>(A switches. press <a>Z</a> in the Fight menu"',
                             "press <a>A</a> to see its quests. Press <a>A</a> when a fish. MASH A to pull the marker up. press <a>X</a> to arm Sync-Tune <g>(SELECT switches. press <a>X</a> in the Fight menu"],
      'Void: fishing' => ['x = "press USE to hook it. MASH USE to reel it in. Mash USE to reel it in! " + "BACK: let it go"', "press A to hook it. MASH A to reel it in. Mash A to reel it in! B: let it go"],
      'Void: the whisk' => ['x = "Mash the Use button to whisk! WHISK! Mash Use!"', "Mash A to whisk! WHISK! Mash A!"],
      'Void: Pokedex forms' => ['def _INTL(t) t end; [["Z", _INTL("Forms")]] + [["Z", _INTL("Shiny / Anomaly")]] + [["USE", _INTL("Browse")]]', [["X", "Forms"], ["X", "Shiny / Anomaly"], ["A", "Browse"]]],
      'Void: the wheel' => [%q(x = "Press Use when the needle's on a number"), "Press A when the needle's on a number"],
      'Void: character choice' => ['BACK_HINT_TEXT = "X to go back"', "B to go back"],
      'Void: character editor' => ['@room_mode ? "X for Done / Cancel" : "X for Done / Back"', "B for Done / Back"],
      'Void: credits' => ['x = ("Hold Action to speed up - Back to skip")', "Hold X to speed up - B to skip"],
    }
    plugins = RetrodexVoid::PLUGINS.to_h
    line.each { |name, (code, out)| assert_equal out, eval(RetrodexSource.apply(code, plugins[name], "test")), name }
    out = RetrodexSource.apply("def pbVoidSpotlight(targets, text, opts = {})\n  text\nend\n", plugins['Void: tutorial'], "test")
    obj = Object.new
    obj.instance_eval(out.sub('def ', 'def self.'))
    assert_equal "Walk up to a Quest Board and press A to see it. Use it.", obj.pbVoidSpotlight(2, "Walk up to a Quest Board and press USE to see it. Use it.")
    assert_nil obj.pbVoidSpotlight(2, nil)
    move = '_INTL("Choose your movement speed. Hold Back while moving to move at the other speed.")'
    def obj._INTL(t) t end
    assert_equal "Choose your movement speed. Hold B while moving to move at the other speed.", obj.instance_eval(RetrodexSource.apply(move, RetrodexVoid::MOVEMENT, "test"))
  end

  def test_void_page_and_pictures
    assert_equal %w[en es fr it], RetrodexVoid::ROWS.keys.sort
    # No L: the game has no speed of its own.
    assert_equal [RetrodexCopper::ROWS['en'].map(&:first) - ['L']], RetrodexVoid::ROWS.values.map { |r| r.map(&:first) }.uniq
    assert_equal 15, RetrodexVoid::PICTURES.length
    assert RetrodexVoid::PICTURES.values.all? { |d| d.respond_to?(:call) }
    RetrodexVoid::GLYPHS.each { |n, g| assert_equal 1, g.map(&:length).uniq.length, n }
    refute RetrodexVoid.game?
  end

  # A tileset that remembers which tiles something was drawn on.
  class OrreSheet
    attr_reader :width, :height, :tiles
    def initialize(width, height, alpha = 0) @width, @height, @alpha, @tiles = width, height, alpha, {} end
    def get_pixel(*) Color.new(0, 0, 0, @alpha) end
    def dispose; end
    def fill_rect(x, y, w, h, color)
      raise "no color" unless color.is_a?(Color)
      raise "outside: #{[x, y, w, h]}" if x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > @width || y + h > @height
      (y / 32..(y + h - 1) / 32).each { |r| (x / 32..(x + w - 1) / 32).each { |c| @tiles[r * 8 + c] = true } }
    end
    def blt(x, y, _from, rect) fill_rect(x, y, rect.width, rect.height, Color.new(0, 0, 0)) end
  end

  # The Tin Tower: every tile its three maps ask for is drawn, and only once.
  def test_orre_tower
    rect = Struct.new(:x, :y, :width, :height)
    Object.const_set(:Rect, rect) unless (had = Object.const_defined?(:Rect))
    draw = ->(sheet) { Bitmap.stub(:new, ->(*a) { OrreSheet.new(*a) }) { RetrodexOrre::Tower.draw(sheet) }; sheet.tiles.keys }
    tiles = draw.(OrreSheet.new(256, 16064))
    rooms = [*10..15, *18..21, 23, *26..31, 43, *104..108, *112..116, *120..124, *128..132, *109..111, *117..119, 134, 174, 182, 190,
             210, 212, 214, 218, 220, 221, 222, 242, 249, 251, *257..259, *265..267, *244..246, *252..254, *260..262, *268..270,
             *288..290, 297, *304..306, *312..314, *328..331, 336, 337, *332..335, *340..343, *348..351]
    roof = [712, 716, 718, 719, *720..724, 726, 727, 728, 732, 736, 740, 744, 748, 752, 756, *760..764, *769..771, *777..779, *793..795, *801..803,
            *880..1135, *1160..1415, *1440..1695]
    pillar = [384, 387, 464, 467, 544, 547, 624].flat_map { |t| (0..9).flat_map { |r| (0..2).map { |c| t + r * 8 + c } } }
    assert_empty rooms + roof + pillar - tiles
    assert_empty tiles.select { |t| t > 1975 }, "over the pictures the game has"
    assert_empty draw.(OrreSheet.new(256, 16064, 255)), "a tileset that has the tower was drawn over"
  ensure
    Object.send(:remove_const, :Rect) if had == false
  end

  # Pokemon Orre: Copper's keys and pages, and the defects of its plugins.
  def test_orre_changes
    RetrodexControls.stub(:game_title, "Pokemon Orre") { assert RetrodexOrre.game? }
    RetrodexControls.stub(:game_title, "Pokemon Copper") { refute RetrodexOrre.game? }
    assert_equal %w[en es fr it], RetrodexOrre::ROWS.keys.sort
    RetrodexOrre::ROWS.each do |lang, rows|
      assert_equal RetrodexCopper::ROWS[lang].map(&:first), rows.map(&:first)
      assert_equal RetrodexOrre::READY[lang], rows.assoc("Y")[1]
    end
    fix = ->(name, code) { RetrodexSource.apply(code, RetrodexOrre::PLUGINS.assoc(name)[1], "test") }
    keys = fix.("Orre: phone buttons in Pika Fly", '[["ENTER - Play Again", 1], ["ESC - Quit", 2]]')
    RetrodexControls.stub(:keyboard?, false) { assert_equal [["A - Play Again", 1], ["B - Quit", 2]], eval(keys) }
    RetrodexControls.stub(:keyboard?, true) { assert_equal [["ENTER - Play Again", 1], ["ESC - Quit", 2]], eval(keys) }
    # A Pokemon never looked at, on the page where the save is chosen (no switches).
    calc = "if @shiny.nil?\nd = 100\nif $game_switches[237]\nchance = 2048\nelse\nchance = 16\nend\n@shiny = d < chance\nend\n@shiny"
    calc = RetrodexSource.apply(calc, RetrodexOrre::PATCHES.assoc("override shiny odds")[2], "test")
    pkmn = Class.new { class_eval "def shiny?\n#{calc}\nend" }.new
    saved = $game_switches
    begin
      $game_switches = nil
      refute pkmn.shiny?
      $game_switches = { 237 => true }
      assert pkmn.shiny?, "the colour was kept before the save was loaded"
    ensure
      $game_switches = saved
    end
    # Me First against a move that does damage: no error, and the move goes on.
    move = Struct.new(:function_code)
    code = fix.("Orre: Me First", "@moveBlacklist.include?(oppMove.function)")
    obj = Object.new
    obj.instance_variable_set(:@moveBlacklist, ["CounterPhysicalDamage"])
    run = ->(opp) { obj.instance_exec(opp) { |oppMove| eval(code, binding) } }
    refute run.(move.new("None"))
    assert run.(move.new("CounterPhysicalDamage"))
    assert_equal "return Effectiveness::NORMAL_EFFECTIVE if !other_type",
                 fix.("Orre: no other type", "return Effectiveness::NORMAL_EFFECTIVE_ONE if !other_type")
    assert_includes fix.("Orre: Pokedex in the save window", '    @sprites["slotinfo"].y = 160'), "? 176 : 160"
  end

  # The texts of Orre that name keys, and no change where the words differ.
  def test_orre_key_texts
    rows = SRC[/^\t\t'RetrodexOrre' => \[\n.*?^\t\t\],\n/m]
    table = eval("{#{rows}}")['RetrodexOrre']
    fix = ->(t) { table.reduce(t) { |x, (re, to)| x.gsub(re, to) } }
    assert_equal "Press A to continue.", fix.("Press Enter to continue.")
    ["Come back when you want to battle again!", "Stay / Back", "Shopping Center"].each { |t| assert_equal t, fix.(t) }
  end

  # Pokemon Copper: the options, the texts and the phone's buttons.
  def test_copper_changes
    name = ->(n) { "MenuHandlers.add(:options_menu, :x, {\n  \"name\"        => _INTL(\"#{n}\"),\n  \"order\"       => 110,\n" }
    out = RetrodexSource.apply(name.("Text Entry") + name.("Screen Size"), RetrodexCopper::OPTIONS, "test")
    assert_includes out, "_INTL(\"Text Entry\"),\n  \"condition\"   => proc { next RetrodexControls.keyboard? },\n"
    assert_includes out, "_INTL(\"Screen Size\"),\n  \"condition\"   => proc { next false },\n"
    text = "Choose whether the game auto\u2010saves every 100 steps."
    assert_includes RetrodexSource.apply(text, RetrodexCopper::AUTOSAVE, "test"), "every 500 steps"
    map = "    text = (@mode == 0) ? _INTL(\"ACTION: Fly\") : _INTL(\"ACTION: Cancel Fly\")\n"
    out = RetrodexSource.apply(map, RetrodexCopper::REGION_MAP, "test")
    obj = Object.new
    def obj._INTL(t) t end
    obj.instance_variable_set(:@mode, 0)
    assert_equal "X: Fly", obj.instance_eval(out)
    obj.instance_variable_set(:@mode, 1)
    assert_equal "X: Cancel Fly", obj.instance_eval(out)
    bag = "          [[\"[D] Search / Sort\", 6, 4]]"
    assert_equal [["[Y] Search / Sort", 6, 4]], eval(RetrodexSource.apply(bag, RetrodexCopper::PLUGINS[0][1], "test"))
    party = '      @can_access_storage ? _INTL("[Special]: To Boxes") : ""'
    obj.instance_variable_set(:@can_access_storage, true)
    assert_equal "[Y]: To Boxes", obj.instance_eval(RetrodexSource.apply(party, RetrodexCopper::PARTY, "test"))
    # The save window of five lines (Pokedex) is 192 high, without it 160.
    box = '    @sprites["slotinfo"].y = 160'
    slot, loc = Struct.new(:y).new, Struct.new(:height).new(192)
    obj.instance_variable_set(:@sprites, { "slotinfo" => slot, "locwindow" => loc })
    code = RetrodexSource.apply(box, RetrodexCopper::PLUGINS[1][1], "test")
    { 192 => 176, 160 => 160 }.each { |high, y| loc.height = high; obj.instance_eval(code); assert_equal y, slot.y }
    wait = "    timer_start = System.unscaled_uptime\n    until System.unscaled_uptime - timer_start >= seconds\n"
    refute_includes RetrodexSource.apply(wait, RetrodexCopper::PLUGINS[2][1], "test"), 'unscaled'
    assert_includes RetrodexCopper::CONTROLS, 'addImage(0, 0, "Graphics/UI/Controls help/bg")'
    assert "Graphics/UI/Controls help/bg".match?(RetrodexCopper::HELP_PICTURE)
    refute "Graphics/UI/Bag/bg".match?(RetrodexCopper::HELP_PICTURE)
    assert_equal %w[en es fr it], RetrodexCopper::ROWS.keys.sort
    assert_equal [8], RetrodexCopper::ROWS.values.map(&:length).uniq
    refute RetrodexCopper.game?
  end

  # R is the page down (JUMPDOWN); every other button stays as it is.
  def test_copper_buttons
    pad = Module.new do
      def self.down=(k) @down = k end
      %i[trigger? press? repeat? release?].each { |m| define_singleton_method(m) { |b, *_| @down == b } }
    end
    2.times { RetrodexCopper.add_buttons(pad) }
    pad.down = Input::R
    assert pad.trigger?(Input::Y)
    assert pad.repeat?(Input::Y)
    refute pad.trigger?(Input::X)
    pad.down = Input::Y
    assert pad.press?(Input::Y)
    refute pad.press?(Input::R)
  end

  # The PC zip's page to set the keys is off on the phone; the Android zip,
  # where it is off already, stays as it is.
  def test_copper_pc_zip
    source = ->(on) { "module SetControls\n  ENABLED = #{on}\n\n  AUTO_SORT = true\nend\n" }
    assert_equal source.(false), RetrodexSource.apply(source.(true), RetrodexCopper::SET_CONTROLS, "test")
    assert_includes [nil, source.(false)], RetrodexSource.apply(source.(false), RetrodexCopper::SET_CONTROLS, "test")
    assert_match(/SET_CONTROLS\) unless \$RETRODEX_DESKTOP$/, SRC)
  end

  # The texts of Copper that name keys, and no change where the words differ.
  def test_copper_key_texts
    rows = SRC[/^\t\t'RetrodexCopper' => \[\n.*?^\t\t\],\n/m]
    table = eval("{#{rows}}")['RetrodexCopper']
    fix = ->(t) { table.reduce(t) { |x, (re, to)| x.gsub(re, to) } }
    {
      "if you want to run, just hold ESC." => "if you want to run, just hold B.",
      "you can click 'Q' to speed things up even more!" => "you can press L to speed things up even more!",
      "Just press SHIFT to open the menu and you can" => "Just press X to open the menu and you can",
      "Click SHIFT to access the menu to view items in your bag and ESC to close it." => "Click X to access the menu to view items in your bag and B to close it.",
      "all you need to do is press SHIFT, and it will Mega Evolve!" => "all you need to do is press X, and it will Mega Evolve!",
      "and then press D to access your PC." => "and then press Y to access your PC.",
      "A SHIFT in the weather. Press on, D!" => "A SHIFT in the weather. Press on, D!",
    }.each { |old, new| assert_equal new, fix.(old) }
  end

  # Sevii Islands, Solar Light: the proc that looks at every new $scene ended
  # with "break", an error in current Ruby when $scene becomes nil.
  def test_scene_watcher_accepts_nil
    changes = RetrodexSolar::BUGS.assoc("Marin Scripting Utilities")[1]
    assert_same changes, RetrodexSevii::BUGS.assoc("Marin's Utilities")[1]
    src = "  trace = ex.backtrace || caller\n  script_id = 1\ntrace_var(:$scene, proc do |object|\n  break unless object\n  $rdx_seen = object\nend)\n"
    watcher = ->(code) { code[/^trace_var.*/m].gsub("$scene", "$rdx_scene") }
    eval(watcher.(src))
    assert_raises(LocalJumpError) { $rdx_scene = nil }
    untrace_var(:$rdx_scene)
    eval(watcher.(RetrodexSource.apply(src, changes, "test")))
    $rdx_scene = 5
    $rdx_scene = nil
    assert_equal 5, $rdx_seen
  ensure
    untrace_var(:$rdx_scene)
  end

  def test_title_does_not_reset
    assert_same RetrodexAfricanvs::TITLE, RetrodexSevii::BUGS.assoc("Title Screen")[1]
    assert_same RetrodexAfricanvs::TITLE, RetrodexAfricanvs::BUGS.assoc("pantalla de titulo luka")[1]
    assert_equal "RESTART_TITLE = false\n", RetrodexSource.apply("RESTART_TITLE = true\n", RetrodexAfricanvs::TITLE, "test")
  end

  # The sparkles of a wild shiny: with Battle Effects off too, and at 1x.
  def test_sevii_shiny_sparkles
    intro = "if shinyBattler?(@battle.battlers[1]) && @battle.battlescene\nend\nif shinyBattler?(@battle.battlers[3]) && @battle.battlescene\nend\n"
    assert_equal intro.gsub(" && @battle.battlescene", ""), RetrodexSource.apply(intro, RetrodexSevii::SHINY_INTRO, "test")
    src = "class SeviiShinyScene\n  attr_reader :seen\n  def pbCommonAnimationShiny(userindex,targetindex,hitnum=0)\n    @seen = [userindex, targetindex, hitnum, RetrodexSevii.shiny]\n    raise 'stop' if hitnum == 9\n    :played\n  end\nend\n"
    eval(RetrodexSource.apply(src, RetrodexSevii::SHINY_SLOW, "test"), TOPLEVEL_BINDING)
    scene = SeviiShinyScene.new
    assert_equal :played, scene.pbCommonAnimationShiny(1, 2)
    assert_equal [1, 2, 0, true], scene.seen
    refute RetrodexSevii.shiny
    assert_raises(RuntimeError) { scene.pbCommonAnimationShiny(1, 2, 9) }
    refute RetrodexSevii.shiny, "the speed comes back after an error too"
  end

  # HGSS Sevii Islands: buttons, options, music and the game's own errors.
  def test_sevii_changes
    out = RetrodexSource.apply("    def buttonToKey(button)\n      [1]\n    end\n", RetrodexSevii::CONTROLS, "test")
    obj = Object.new
    obj.instance_eval("#{out.gsub("def button", "def self.button")}")
    # The keys of the phone's A, B, X/START, L, R and SELECT (win32_wrap's table).
    { 13 => 0x43, 12 => 0x58, 11 => 0x5A, 17 => 0x51, 18 => 0x57, 25 => 0x41 }.each { |b, key| assert_includes obj.buttonToKey(b), key }
    assert_equal [1], obj.buttonToKey(22)
    keys = RetrodexSevii::KEYS.values.flatten
    assert_equal keys.uniq, keys
    refute_includes keys, 0x44
    menu = "    # Hold\n    @runstyle    = 1   # Run\n    @PokemonOptions=pbAddOnOptions(@PokemonOptions)\n      optionname=_INTL(\"Set Controls\")\n" \
           "           scene=PokemonControlsScene.new\n           screen=PokemonControls.new(scene)\n           pbFadeOutIn(99999) {\n              screen.pbStartScreen\n            }\n"
    out = RetrodexSource.apply(menu, RetrodexSevii::OPTIONS, "test")
    assert_includes out, "@runstyle    = 0   # Run"
    assert_includes out, "RetrodexKeysPage.show\n"
    refute_includes out, "PokemonControls"
    assert_equal "ret = false", RetrodexSource.apply("ret = system(\"Data/transfer_hgss.exe\")", RetrodexSevii::TRANSFER[0, 1], "test")
    code = RetrodexSource.apply("    begin\n      msg = _ISPRINTF(\"What's the ID of the Trainer?\")\n    end\n", RetrodexSevii::ONLINE, "test")
    said = []
    obj.define_singleton_method(:pbDisplay) { |t| said << t }
    def obj._INTL(t) t end
    assert_equal false, obj.instance_eval("def self.go\n#{code}end\ngo")
    assert_equal ["The online server is down at the moment."], said
    assert_equal %w[en es fr it], RetrodexSevii::ROWS.keys.sort
    assert_equal [8], RetrodexSevii::ROWS.values.map(&:length).uniq
    refute RetrodexSevii.game?
  end

  def test_sevii_music
    file = Struct.new(:name)
    cmd = Struct.new(:code, :parameters)
    page = Struct.new(:list).new([cmd.new(241, [file.new("S - Islands 6 & 7")]), cmd.new(250, [file.new("S - Islands 6 & 7")])])
    map = Struct.new(:bgm, :events).new(file.new("S - Rustboro & Mauville"), { 1 => Struct.new(:pages).new([page]) })
    RetrodexSevii.fix_map(map)
    assert_equal "S - Rustboro_Mauville", map.bgm.name
    assert_equal ["S - Islands 6_7", "S - Islands 6 & 7"], page.list.map { |c| c.parameters[0].name }
  end

  def test_sevii_tile_puzzle_keys
    line = RetrodexSevii::TILES[0][0]
    out = RetrodexSource.apply(line, RetrodexSevii::TILES, "test")
    text = line[/"(.*)"/, 1]
    assert_equal %(Kernel.pbMessage(RetrodexKeyTexts.fix("#{text}"))), out
    re, to = RetrodexKeyTexts::GAMES["RetrodexSevii"][1]
    assert_equal "Controls: X - rotate; arrows - move around; A - lock onto tile/finish; B - give up.", text.sub(re, to)
  end

  # Credits: every picture is loaded once, then all are freed.
  def test_sevii_credits
    line = %(@sprites["overlay"].bitmap = Bitmap.new("Graphics/Pictures/Credits/overlay1_"+n.to_s)\n)
    ending = RetrodexSevii::CREDITS.last[0]
    sizes = "      Graphics.resize_screen(512+512,384)\n        Graphics.resize_screen(512,384)\n"
    out = RetrodexSource.apply(sizes + line * 49 + ending, RetrodexSevii::CREDITS, "test")
    assert_equal 49, out.scan('RetrodexSevii.credits("overlay1_"+n.to_s)').length
    refute_includes out, "Bitmap.new"
    assert_includes out, "RetrodexSevii.free_credits"
    # The wide screen, and the normal one after it, keep their shape.
    assert_equal 2, out.scan(/resize_screen\(.*\)\n +RetrodexSevii\.shape\n/).length
  end

  # Southern Island: a wild double battle with one Pokemon that can fight starts
  # with the second place empty; with two, or against a trainer, nothing changes.
  class SeviiOneBattler
    attr_reader :pokemon, :index
    def initialize(index) @index = index end
    def pbInitialize(pkmn, _i, _batonpass) @pokemon = pkmn end
    def name() @pokemon.name end
  end

  def sevii_one_battle(hps, opponent = nil)
    one = RetrodexSevii::ONE_POKEMON
    body = "        sendout1=pbFindNextUnfainted(@party1,0)\n        sendout2=pbFindNextUnfainted(@party1,sendout1+1)\n" +
           one[0][0] + " have two\")\n        end\n        @battlers[0].pbInitialize(@party1[sendout1],sendout1,false)\n" +
           one[1][0] + "getBattlerPokemon(@battlers[0]).name,getBattlerPokemon(@battlers[2]).name))\n      end\n" + one[3][0]
    src = "class SeviiOneBattle\n  attr_reader :battlers, :shown, :sent\n" \
          "  def initialize(party, opponent) @party1 = party; @opponent = opponent; @doublebattle = true; @battlers = (0..3).map { |i| RetrodexGamesTest::SeviiOneBattler.new(i) }; @shown = []; @scene = self end\n" \
          "  def sprites() {\"battlebox2\" => nil} end\n" \
          "  def pbFindNextUnfainted(party, start) (start...party.length).find { |i| party[i].hp > 0 } || -1 end\n" \
          "  def getBattlerPokemon(b) b end\n" \
          "  def _INTL(s, *a) s.gsub(/\\{(\\d)\\}/) { a[$1.to_i - 1] } end\n" \
          "  def pbDisplayBrief(m) @shown << m end\n" \
          "  def pbSendOutInitial(*a) @sent = a end\n" \
          "  def start\n      if false\n      else\n" + RetrodexSource.apply(body, one, "test") + "  end\nend\n"
    eval(src, TOPLEVEL_BINDING)
    mon = Struct.new(:name, :hp)
    party = hps.each_with_index.map { |hp, i| mon.new("P#{i}", hp) }
    battle = SeviiOneBattle.new(party, opponent)
    battle.start
    [battle, party]
  end

  def test_sevii_double_battle_with_one_pokemon
    battle, party = sevii_one_battle([50, 0])
    assert_equal ["Go! P0!"], battle.shown
    assert_same party[0], battle.battlers[0].pokemon
    assert_nil battle.battlers[2].pokemon, "the second place stays empty"
    assert_equal [false, 0, party[0]], battle.sent[0, 3]
    battle, party = sevii_one_battle([0, 30, 0])
    assert_same party[1], battle.battlers[0].pokemon
    battle, party = sevii_one_battle([50, 0, 40])
    assert_equal ["Go! P0 and P2!"], battle.shown
    assert_same party[2], battle.battlers[2].pokemon
    assert_equal [true, 0, party[0], 2, party[2]], battle.sent
    assert_raises(RuntimeError) { sevii_one_battle([50], :trainer) }
    assert_raises(RuntimeError) { sevii_one_battle([0, 0]) }
  end

  def test_sevii_empty_box_and_send_out
    box_class = Class.new do
      attr_accessor :battler, :shown, :made
      def setUp() @made = true end
      def visible=(v) @shown = v end
    end
    box = box_class.new
    box.battler = SeviiOneBattler.new(2)
    RetrodexSevii.empty_box(box)
    assert box.made
    box.visible = true
    assert_equal false, box.shown, "no box while the place is empty"
    box.battler.pbInitialize(Struct.new(:name).new("Revived"), 1, false)
    box.visible = true
    assert_equal true, box.shown, "a Pokemon sent there later shows its box"
    RetrodexSevii.empty_box(Object.new)
    # Only the player's send out changes, not the trainer's one above it.
    old, new = RetrodexSevii::ONE_SENDOUT[0]
    trainer = "    max = @firstsendout ? (@battle.doublebattle ? 2 : 1) : 1\n    # sets up\n"
    out = RetrodexSource.apply(trainer + old + " = 1\n", RetrodexSevii::ONE_SENDOUT, "test")
    assert_equal trainer + new + " = 1\n", out
    assert_includes new, "@battle.battlers[2].pokemon ? 2 : 1"
  end

  # Every change to a script expects a text that is there once per change.
  def test_sevii_errors
    contrary = RetrodexSevii::BUGS.assoc("PokeBattle_BattlerEffects")[1]
    # The method before each one has the same lines, where upanim and downanim exist.
    plain = contrary.map { |old, _| old.sub("attacker,false,nil,", "attacker,showMessages,move,") }
    src = plain.zip(contrary.map(&:first)).flatten.join
    out = RetrodexSource.apply(src, contrary, "test")
    assert_equal plain.zip(contrary.map(&:last)).flatten.join, out
    refute_match(/if (up|down)anim/, contrary.map(&:last).join)
    rules = RetrodexSevii::BUGS.assoc("PBattle_OrgBattle")[1]
    out = RetrodexSource.apply("rules.setRuleset(StandardRules(3,50))\n" * 3, rules, "test")
    assert_equal 3, out.scan("StandardRules.new(3,50)").length
    run = RetrodexSevii::BUGS.assoc("PokeBattle_Battle")[1]
    out = RetrodexSource.apply(run[0][0], run, "test")
    refute_includes out, "[i]"
  end

  # Game.ini as RPG Maker XP saves it: an accent in the title is Windows-1252.
  def test_game_ini_with_an_accented_title
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        assert_equal "", RetrodexScriptNames.game_ini
        File.binwrite("Game.ini", "[Game]\r\nTitle=Pok\xE9mon Solar Light & Lunar Dark\r\n".b)
        ini = RetrodexScriptNames.game_ini
        assert ini.valid_encoding?
        assert_nil ini =~ /^\s*Title\s*=\s*Xenoverse/i
        assert_equal "Pok\u00e9mon Solar Light & Lunar Dark", ini[/^Title=(.*)$/, 1].strip
        File.binwrite("Game.ini", "[Game]\nTitle=Pok\u00e9mon X\n")
        assert_includes RetrodexScriptNames.game_ini, "Pok\u00e9mon X"
      end
    end
    refute_includes SRC, "File.read('Game.ini')"
  end

  def solar_v1(files)
    key = 0xDEADCAFE
    step = -> { k = key; key = (key * 7 + 3) & 0xFFFFFFFF; k }
    files.reduce("RGSSAD\0\x01".b) do |out, (name, data)|
      out << [name.bytesize ^ step.call].pack("V")
      name.each_byte { |c| out << (c ^ (step.call & 255)).chr }
      out << [data.bytesize ^ step.call].pack("V") << data.b
    end
  end

  def solar_v3(files)
    key = (7 * 9 + 3) & 0xFFFFFFFF
    pad = [key].pack("V").bytes
    out = "RGSSAD\0\x03".b + [7].pack("V")
    files.each do |name, data|
      out << [100, data.bytesize, 5, name.bytesize].map { |n| n ^ key }.pack("V4")
      out << name.bytes.each_with_index.map { |c, i| c ^ pad[i % 4] }.pack("C*")
    end
    out << [0, 0, 0, 0].map { |n| n ^ key }.pack("V4")
  end

  # Solar Light asks for Graphics/windowskins, its archive has Windowskins.
  def test_archived_files_ignore_case
    files = [["Graphics\\Windowskins\\frlgtextskin.png", "abcde"], ["Data\\Map001.rxdata", ""], ["Graphics\\Pok\u00e9.png", "x"]]
    { "Game.rgssad" => solar_v1(files), "Game.rgss3a" => solar_v3(files) }.each do |name, data|
      Dir.mktmpdir do |dir|
        Dir.chdir(dir) do
          File.binwrite(name, data)
          RetrodexArchive.instance_variable_set(:@names, nil)
          assert_equal "Graphics/Windowskins/frlgtextskin.png", RetrodexArchive.find("./Graphics\\windowskins/frlgtextskin.png")
          assert_equal "Graphics/Pok\u00e9.png", RetrodexArchive.find("graphics/pok\u00e9.PNG")
          assert_nil RetrodexArchive.find("Graphics/windowskins/other.png")
          assert_nil RetrodexArchive.find(nil)
        end
      end
    end
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        ["", "RGSSAD\0\x01\x01\x02", "not an archive"].each do |bad|
          File.binwrite("Game.rgssad", bad)
          RetrodexArchive.instance_variable_set(:@names, nil)
          assert_nil RetrodexArchive.find("Data/x.rxdata")
        end
      end
    end
  ensure
    RetrodexArchive.instance_variable_set(:@names, nil)
  end

  def test_solar_changes
    keys = RetrodexSolar::KEYS.map(&:first).join("\n")
    out = RetrodexSource.apply(keys, RetrodexSolar::KEYS, "test")
    # X/START (Z) is only the menu, R (W) only turns pages, SELECT (A) and Y (D) use the items.
    assert_equal 1, out.scan("0x5A").length
    assert_match(/Input::R;.*0x57/, out)
    assert_match(/Input::F5;.*0x44,0x41/, out)
    map = RetrodexSolar::SCENE_MAP.map(&:first).join("\n")
    out = RetrodexSource.apply(map, RetrodexSolar::SCENE_MAP, "test")
    assert_includes out, "if Input.trigger?(Input::A)\n      unless pbMapInterpreterRunning?"
    refute_includes out, "Input::B"
    assert_includes RetrodexSource.apply(RetrodexSolar::RUN[0][0], RetrodexSolar::RUN, "test"), "Input.press?(Input::B)"
    summary = "x\n mapname = INTL(\"a\")\n mapname = INTL(\"b\")\n"
    bugs = RetrodexSolar::BUGS.to_h
    refute_match(/= INTL\(/, RetrodexSource.apply(summary, bugs["PScreen_Summary"], "test"))
    assert_includes RetrodexSource.apply("  trace = ex.backtrace || caller\n  script_id = 1", bugs["Marin Scripting Utilities"][0, 1], "test"), "raise ex\n"
    assert_includes RetrodexSource.apply("getCurrentStorage.pbDelete(pkmn)", bugs["Pokemon_Storage"], "test"), "(box,index)"
    assert_includes RetrodexSource.apply("if !scene.pbIsOpposing?(attacker.index)", bugs["PItem_ItemEffects"], "test"), "battler.battle"
    refute RetrodexSolar.game?
  end

  def test_solar_berry
    list = [Struct.new(:parameters).new(["Kernel.pbItemBall(:WACCANBERRY)", 3]), Struct.new(:parameters).new([])]
    RetrodexSolar.fix_list(list)
    assert_equal ["Kernel.pbItemBall(:WACANBERRY)", 3], list[0].parameters
  end

  # "X BACK" on the region map and Pokegear pages, only where the disc is.
  def test_top_right_back_label
    keys = RetrodexSlotKeys::TOP_PICTURES
    hit = ->(path) { keys.select { |re, _| path =~ re }.values }
    assert_equal [[[410, 2, "B"]]], hit.("Graphics/Pictures/mapbg")
    assert_equal [[[410, 2, "B"]]], hit.("Graphics/Pictures/Pokegear/bg_f.png")
    assert_equal [[[410, 2, "B"]]], hit.("Graphics/Pictures/pokegearbgf")
    assert_equal [[[402, 18, "B"]]], hit.("Graphics/Pictures/Pokegear/badgebg")
    assert_equal %w[A A B], hit.("Graphics/Pictures/phonebg")[0].map(&:last)
    assert_empty hit.("Graphics/Pictures/Bag/bg")
    pic = Class.new do
      attr_reader :rects, :texts
      def initialize(on) @on = on; @rects = []; @texts = []; end
      def font; @font ||= Struct.new(:size, :color).new; end
      def draw_text(*a) @texts << a[4]; end
      def width; 512; end
      def height; 384; end
      def get_pixel(x, y)
        inside = (x - 421.5)**2 + (y - 13.5)**2 <= 144
        @on && inside ? Color.new(248, 248, 248) : Color.new(32, 48, 152)
      end
      def fill_rect(*r) @rects << r; end
    end
    RetrodexControls.stub(:ink_offset, 0) do
      off = pic.new(false)
      RetrodexSlotKeys.draw_top(off, [[410, 2, "B"]])
      assert_empty off.texts
      on = pic.new(true)
      RetrodexSlotKeys.draw_top(on, [[410, 2, "B"], [290, 2, "A"]])
      assert_equal ["B"], on.texts
      assert_equal 3, on.rects.length
    end
  end

  def test_africanvs_changes
    map = "    if Input.trigger?(Input::B)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled or $game_player.moving?\n      end\n    end\n" \
          "    if Input.trigger?(Input::A)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem && $PokemonSystem.runstyle==1\n"
    out = RetrodexSource.apply(map, RetrodexAfricanvs::SCENE_MAP, "test")
    assert_match(/Input::A\)\n      unless pbMapInterpreterRunning\?/, out)
    assert_match(/Input::B\)\n      if !pbMapInterpreterRunning\?/, out)
    refute RetrodexAfricanvs.game?
    assert_equal [0x74, 0x41], RetrodexAfricanvs.item_keys
    assert_match RetrodexAfricanvs.picture("Pictures/Tecla3"), "Graphics/Pictures/Tecla3"
    refute_match RetrodexAfricanvs.picture("Pictures/Tecla3"), "Graphics/Pictures/Tecla33"
  end

  # While arm wrestling (map 59) SELECT and Y belong to the minigame.
  def test_africanvs_arm_wrestling
    old = [$game_map, $game_switches]
    $game_map = Struct.new(:map_id).new(59)
    $game_switches = { 289 => true }
    assert RetrodexAfricanvs.wrestling?
    assert_equal [0x74], RetrodexAfricanvs.item_keys
    $game_switches = {}
    refute RetrodexAfricanvs.wrestling?
    assert_equal [0x74, 0x41], RetrodexAfricanvs.item_keys
    $game_map.map_id = 258
    assert_equal [0x74], RetrodexAfricanvs.item_keys
  ensure
    $game_map, $game_switches = old
  end

  # A game saved in Tarento before an update kept the old rules of the tileset:
  # a soldier's step was refused and the scene never ended.
  def test_africanvs_saved_map
    src = "      if magicNumberMatches\n             $MapFactory.setMapChanged($game_map.map_id)\n      end\n"
    out = RetrodexSource.apply(src, RetrodexAfricanvs::LOAD, "test")
    assert_operator out.index("refresh_tilesets"), :<, out.index("setMapChanged")
    RubyVM::InstructionSequence.compile(out)
    old = $data_tilesets
    fields = Struct.new(:tileset_name, :autotile_names, :passages, :priorities, :terrain_tags, :fog_name)
    $data_tilesets = { 24 => fields.new("hgss", %w[flores], :new_passages, :new_priorities, :new_tags, "new fog") }
    game_map = Object.new
    { map: Struct.new(:tileset_id).new(24), autotile_names: %w[cascada], passages: :old, fog_name: "fog of an event" }.each { |k, v| game_map.instance_variable_set("@#{k}", v) }
    lost = Object.new
    lost.instance_variable_set(:@map, Struct.new(:tileset_id).new(99))
    lost.instance_variable_set(:@passages, :old)
    RetrodexAfricanvs.refresh_tilesets(Struct.new(:maps).new([lost, game_map]))
    get = ->(o, k) { o.instance_variable_get("@#{k}") }
    assert_equal [%w[flores], :new_passages, :new_priorities, :new_tags, "hgss"],
                 %w[autotile_names passages priorities terrain_tags tileset_name].map { |k| get.(game_map, k) }
    assert_equal "fog of an event", get.(game_map, :fog_name)
    assert_equal :old, get.(lost, :passages)
  ensure
    $data_tilesets = old
  end

  # Its Italian translation: keys of a PC in the texts, and a notice that was
  # written in Spanish for every language.
  def test_africanvs_italian_words
    rows = RetrodexKeyTexts::GAMES["RetrodexAfricanvs"]
    fix = ->(text) { rows.reduce(text) { |out, (re, to)| out.gsub(re, to) } }
    assert_equal "Se premi R riporrai", fix.("Se premi il tasto CTRL riporrai")
    assert_equal "Premi A per fermare il cursore", fix.("Premi il tasto C per fermare il cursore")
    assert_equal "Premi SELECT per scorrere la descrizione", fix.("Premi A per scorrere la descrizione")
    assert_equal "REGISTRAZIONE\nPremi B per annullare.", fix.("REGISTRAZIONE\nPremi ESC per annullare.")
    src = "        setLogro(5, 3)\n        pbSEPlay(\"MiningAllFound\")\n        Kernel.pbMessage(\"\u00a1Logro!\")\n      end\n"
    out = RetrodexSource.apply(src, RetrodexAfricanvs::UNLOCKED, "test")
    assert_includes out, "Kernel.pbMessage(RetrodexAfricanvs.unlocked || \"\u00a1Logro!\")"
    old = $PokemonSystem
    words = [0, 1, 2].map { |n| $PokemonSystem = Struct.new(:language).new(n); RetrodexAfricanvs.unlocked }
    assert_equal [nil, "Achievement unlocked!", "Obiettivo sbloccato!"], words
  ensure
    $PokemonSystem = old
  end

  def test_africanvs_events
    audio = Struct.new(:name)
    cmd = ->(code, *params) { RPG::EventCommand.new(code, 0, params) }
    page = Struct.new(:list); ev = Struct.new(:pages); map = Struct.new(:events, :bgm)
    list = [cmd.(241, audio.new("Preparaci\u00f3n".b)), cmd.(241, audio.new("espartaco")), cmd.(355, "SalonDeFama.registrar"), cmd.(355, "foo"), cmd.(0)]
    m = map.new({ 1 => ev.new([page.new(list)]) }, audio.new("pax romana"))
    RetrodexAfricanvs.fix_map(m)
    assert_equal %w[Preparacion espartaco], list[0, 2].map { |c| c.parameters[0].name }
    assert_equal [241, 241, 355, 0], list.map(&:code)
    assert_equal "foo", list[2].parameters[0]
    assert_equal "pax-romana", m.bgm.name
  end

  # Gadir Deluxe closed at the start: "next" outside of a loop is refused by
  # Ruby 3.1. The other "next", inside each_with_index, stays.
  def test_gadir_battle_info_compiles
    old = [
      "class GadirInfo\n  def draw(stage, active, log)\n    if active\n",
      "          [1, 0].each_with_index do |minus, i|\n          next if minus <= 0\n          log << :loop\n          end\n",
      "          minus = 4 - (stage.abs)\n          next if minus <= 0\n          minus.times { log << :point }\n",
      "    end\n    log << :types\n  end\nend\n",
    ].join
    assert_raises(SyntaxError) { RubyVM::InstructionSequence.compile(old) }
    new = RetrodexSource.apply(old, RetrodexGadir::BUGS.assoc("Info Combate")[1], "test")
    assert_includes new, "next if minus <= 0\n          log << :loop"
    eval(new, TOPLEVEL_BINDING)
    log = []
    GadirInfo.new.draw(3, true, log)
    assert_equal [:loop, :point, :types], log
    # At 4 stages and over there are no points left, and the rest is drawn.
    [4, -6].each do |stage|
      log = []
      GadirInfo.new.draw(stage, true, log)
      assert_equal [:loop, :types], log
    end
  end

  def test_gadir_menu
    menu = "        if Input.trigger?(Input::F5)\n        if Input.trigger?(Input::F6)\n        if Input.trigger?(Input::F7)\n        if Input.trigger?(Input::F9)\n"
    out = RetrodexSource.apply(menu, RetrodexGadir::MENU, "test")
    assert_match(/F6\) \|\| Input\.trigger\?\(Input::L\)/, out)
    assert_match(/F9\) \|\| Input\.trigger\?\(Input::Z\)/, out)
    refute RetrodexGadir.game?
    assert_equal %w[en es fr it], RetrodexGadir::ROWS.keys.sort
    assert_equal [8], RetrodexGadir::ROWS.values.map(&:length).uniq
  end

  # Fly without the Med Kit: the text of the shortcuts starts from an empty one.
  # A save from the cloud is put next to Game.ini; the game reads "Guardar".
  # Runs the block with: put(name, text, seconds from now), which starts the
  # game after it, and files: what is in Guardar.
  def gadir_saves
    require "tmpdir"
    Dir.mktmpdir do |dir|
      own = File.join(dir, "Guardar")
      write = lambda do |file, text, age|
        IO.binwrite(file, text)
        File.utime(Time.now + age, Time.now + age, file)
      end
      put = lambda do |text, age = 0, name = "Partida_JessWishes1.rxdata"|
        write.(File.join(dir, name), text, age)
        RetrodexGadir.bring_saves(dir)
        refute File.exist?(File.join(dir, name))
      end
      game = lambda do |text, age = 0, name = "Partida_JessWishes1.rxdata"|
        Dir.mkdir(own) unless File.directory?(own)
        write.(File.join(own, name), text, age)
      end
      files = lambda do
        Dir.children(own).sort.to_h { |n| [n.sub("Partida_JessWishes", ""), IO.binread(File.join(own, n))] }
      end
      yield put, game, files, dir
    end
  end

  def test_gadir_save_from_the_cloud_on_a_new_phone
    gadir_saves do |put, _game, files, dir|
      IO.binwrite(File.join(dir, "Other.rxdata"), "x")
      put.("cloud")
      assert_equal({ "1.rxdata" => "cloud" }, files.())
      assert File.exist?(File.join(dir, "Other.rxdata"))
      # The same one again.
      put.("cloud")
      assert_equal({ "1.rxdata" => "cloud" }, files.())
    end
  end

  # Whatever the dates say (older, later, in the future), the one that arrives
  # is used and the other one is kept.
  def test_gadir_different_save_is_kept
    [[-900, 0], [0, -900], [0, 90_000], [90_000, 0]].each do |mine, other|
      gadir_saves do |put, game, files, _dir|
        game.("game", mine)
        put.("cloud", other)
        assert_equal({ "1.rxdata" => "cloud", "1.rxdata.retrodex-1.bak" => "game" }, files.())
      end
    end
  end

  # Two devices in turn: the game writes, then the other one's save arrives.
  def test_gadir_two_devices_in_turn
    gadir_saves do |put, game, files, _dir|
      (1..6).each do |n|
        game.("here#{n}")
        put.("there#{n}")
        now = files.()
        assert_equal "there#{n}", now["1.rxdata"]
        assert_equal "here#{n}", now["1.rxdata.retrodex-#{n}.bak"]
        assert_equal [n, 3].min + 1, now.size
      end
      assert_equal({ "1.rxdata" => "there6", "1.rxdata.retrodex-4.bak" => "here4",
                     "1.rxdata.retrodex-5.bak" => "here5", "1.rxdata.retrodex-6.bak" => "here6" }, files.())
    end
  end

  # From 9 to 10 the order is by number; the last copy is not made twice.
  def test_gadir_copies_already_there
    gadir_saves do |put, game, files, _dir|
      [8, 9, 10].each { |n| game.("c#{n}", 0, "Partida_JessWishes1.rxdata.retrodex-#{n}.bak") }
      game.("c10")
      put.("a")
      assert_equal ["a", "c8", "c9", "c10"], files.().values_at("1.rxdata", *[8, 9, 10].map { |n| "1.rxdata.retrodex-#{n}.bak" })
      put.("b")
      assert_equal({ "1.rxdata" => "b", "1.rxdata.retrodex-10.bak" => "c10", "1.rxdata.retrodex-11.bak" => "a",
                     "1.rxdata.retrodex-9.bak" => "c9" }, files.())
    end
  end

  # Each save has its own copies: slot 1 is not slot 10, nor the one without a number.
  def test_gadir_several_saves
    gadir_saves do |put, game, files, dir|
      names = %w[Partida_JessWishes Partida_JessWishes1 Partida_JessWishes10 Respaldo].map { |n| "#{n}.rxdata" }
      names.each { |n| game.("old #{n}", 0, n) }
      names.each { |n| IO.binwrite(File.join(dir, n), "new #{n}") }
      RetrodexGadir.bring_saves(dir)
      now = files.()
      assert_equal 8, now.size
      names.each do |n|
        k = n.sub("Partida_JessWishes", "")
        assert_equal ["new #{n}", "old #{n}"], [now[k], now["#{k}.retrodex-1.bak"]]
      end
    end
  end

  # The copy can't be written: both saves stay where they are.
  def test_gadir_save_stays_when_the_copy_fails
    gadir_saves do |put, _game, files, dir|
      put.("one")
      top = File.join(dir, "Partida_JessWishes1.rxdata")
      IO.binwrite(top, "two")
      File.stub(:open, ->(*) { raise Errno::ENOSPC }) { RetrodexGadir.bring_saves(dir) }
      assert_equal "two", IO.binread(top)
      assert_equal({ "1.rxdata" => "one" }, files.())
    end
  end

  # The Battle Frontier saves with no name: to the game in use, or the first
  # free slot when it was never saved.
  def test_gadir_battle_frontier_saves_to_the_slot_in_use
    changes = RetrodexGadir::BUGS.find { |name, _| name == "MULTIPLES PARTIDAS" }[1]
    code = "def pbSave(safesave=false,archivo=NOMBREPARTIDA)\n  [safesave, archivo]\nend"
    changes.each { |from, to| assert_includes code, from; code = code.sub(from) { to } }
    game = Class.new { class_eval(code) }.new
    old = $game_temp
    $game_temp = Struct.new(:archivoguardado).new("Partida_JessWishes3")
    assert_equal [true, "Partida_JessWishes3"], game.pbSave(true)
    assert_equal [true, "Partida_JessWishes3"], game.pbSave(true, nil)
    assert_equal [false, "Respaldo"], game.pbSave(false, "Respaldo")
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        Dir.mkdir("Guardar")
        IO.binwrite("Guardar/Partida_JessWishes1.rxdata", "x")
        $game_temp.archivoguardado = nil
        assert_equal [true, "Partida_JessWishes2"], game.pbSave(true)
        assert_equal "Partida_JessWishes2", $game_temp.archivoguardado
        (2..10).each { |n| IO.binwrite("Guardar/Partida_JessWishes#{n}.rxdata", "x") }
        $game_temp.archivoguardado = nil
        assert_equal [true, "Partida_JessWishes"], game.pbSave(true)
      end
    end
  ensure
    $game_temp = old
  end

  # Y is the turbo while playing, not in the menus nor while typing.
  def test_gadir_turbo
    temp = Struct.new(:in_menu)
    old = $game_temp
    check = lambda do |keys, menu, typing|
      $game_temp = temp.new(menu)
      Input.stub(:trigger?, ->(k) { keys.include?(k) }) { Input.stub(:text_input, typing) { RetrodexGadir.turbo_key? } }
    end
    assert check.([Input::Z], false, false)
    refute check.([Input::Z], true, false)
    refute check.([Input::Z], false, true)
    assert check.([Input::ALT], true, false)
    refute check.([], false, false)
  ensure
    $game_temp = old
  end

  def test_gadir_select_is_f5
    out = RetrodexSource.apply("if Input.trigger?(Input::F5) && x\n", RetrodexGadir::SELECT, "test")
    assert_equal "if (Input.trigger?(Input::F5) || Input.trigger?(Input::X)) && x\n", out
  end

  def test_gadir_shortcuts_without_the_first
    src = "    if $PokemonBag.pbHasItem?(674)\n      loctext = _INTL(\"{1}\", \"[F5]\")\n    end\n" \
          "    if $PokemonBag.pbHasItem?(807)\n      loctext += _INTL(\"{1}\", \"[F6]\")\n    end\n" \
          "    loctext += \"[F7]\"\n    loctext += \"[F9]\"\n    loctext += \"[Z]\"\n    loctext\n"
    out = RetrodexSource.apply(src, RetrodexGadir::LABELS, "test")
    old = $PokemonBag
    $PokemonBag = Object.new
    def $PokemonBag.pbHasItem?(n) n == 807 end
    ctx = Object.new
    def ctx._INTL(text, *args) args.each_with_index { |a, i| text = text.sub("{#{i + 1}}", a) }; text end
    RetrodexControls.stub(:keyboard?, false) { assert_equal "[L][R][Y][X]", ctx.instance_eval(out) }
    RetrodexControls.stub(:keyboard?, true) { assert_equal "[F6][F7][F9][Z]", ctx.instance_eval(out) }
  ensure
    $PokemonBag = old
  end

  # Errors of the game itself, on the lines as they are in its scripts.
  def test_gadir_battle_errors
    fix = lambda do |name, src|
      rows = RetrodexGadir::BUGS.select { |n, _| n == name }.flat_map(&:last)
      out = RetrodexSource.apply(src, rows.select { |old, _| src.include?(old) }, "test")
      refute_equal src, out
      out
    end
    run = fix.("PokeBattle_Battle", "    if pbIsOpposing?(idxPokemon)\n      return 0 if @opponent\n      @choices[i][0]=5 # run\n      @choices[i][1]=0 \n      @choices[i][2]=nil\n      return -1\n    end\n")
    battle = Class.new { attr_reader :choices; def initialize() @choices = Array.new(4) { [0, 0, 0] } end; def pbIsOpposing?(i) i.odd? end }
    battle.class_eval("def run(idxPokemon)\n#{run}end")
    wild = battle.new
    assert_equal(-1, wild.run(1))
    assert_equal [5, 0, nil], wild.choices[1]
    assert_equal "stones=[:A,:VINCULOSTARM,:B]", fix.("PItem_Items", "stones=[:A,VINCULOSTARM,:B]")
    darts = fix.("PokeBattle_Battler", "    destinybond=false\n    for i in 0...numhits\n      seen << originalTarget\n    end\n    seen\n")
    assert_equal [:foe, :foe], Object.new.instance_eval("target = :foe; numhits = 2; seen = []\n#{darts}")
    refute_match(/ROLLOUT_UPDATED/, fix.("Info Combate", 'x if (effect != 0 && !ROLLOUT_UPDATED)' + "\n" + 'y if (effect != 0 && ROLLOUT_UPDATED)'))
  end

  # The texts of Gadir that name keys, and no change where the words differ.
  def test_gadir_texts
    rows = SRC[/^\t\t'RetrodexGadir' => \[\n.*?^\t\t\],\n/m]
    table = eval("{#{rows}}")['RetrodexGadir']
    fix = ->(s) { table.reduce(s) { |t, (re, to)| t.gsub(re, to) } }
    assert_equal "Press the <b>B button</b> to run.", fix.("Press the <b>Z key</b> to run.")
    assert_equal "Pulsa el <b>bot\u00f3n B</b> para correr.", fix.("Pulsa la <b>tecla Z</b> para correr.")
    assert_equal "los puedes asignar al <b>bot\u00f3n SELECT</b> para", fix.("los puedes asignar a la <b>tecla F5</b> para")
    assert_equal "A \u2013 Confirm, interact, talk, check.", fix.("C / Enter / Space \u2013 Confirm, interact, talk, check.")
    assert_equal "B - Cancel. X - Open the main menu.", fix.("X - Cancel, open the main menu.")
    assert_equal "SELECT - Use Key Item.", fix.("F5 - Use Key Item.")
    assert_equal "If you press Y in the menu, you can", fix.("If you press the P key in the menu, you can")
    assert_equal "press X to access the Pok\u00e9mon Ride", fix.("press Z to access the Pok\u00e9mon Ride")
    assert_equal "Press Y to activate a x1.4", fix.("Press ALT to activate a x1.4")
    assert_equal "Badges: Press A", fix.("Badges: Press C")
  end

  # The discs of the slot machine; a picture with a plain top stays as it is.
  def test_slot_machine_buttons
    assert_match RetrodexSlotKeys::PICTURE, "Graphics/Pictures/Slot Machine/bg"
    assert_match RetrodexSlotKeys::PICTURE, "Graphics/UI/Slot Machine/bg.png"
    refute_match RetrodexSlotKeys::PICTURE, "Graphics/Pictures/Slot Machine/images"
    bmp = Struct.new(:width, :top, :rects) do
      def get_pixel(x, _y); [294, 414].include?(x) ? top : :back; end
      def fill_rect(*r); rects << r; end
    end
    [bmp.new(512, :back, []), bmp.new(640, :ink, [])].each do |b|
      RetrodexSlotKeys.draw(b)
      assert_empty b.rects
    end
  end

  # Insurgence gives Bitmap's initialize another name: with a prepended module
  # each picture called itself without end.
  def test_pictures_with_a_game_that_renames_initialize
    klass = Class.new { attr_reader :args; def initialize(*a) @args = a end }
    drawn = []
    pictures = { /Controls/ => [512, 384, ->(b) { drawn << b.args }], /Bar/ => [nil, nil, ->(b) { drawn << b.args }] }
    RetrodexControls.stub(:pictures, pictures) do
      RetrodexControls.wrap_pictures(klass)
      klass.class_eval do
        alias_method :mkxp_initialize, :initialize
        def initialize(*a) mkxp_initialize(*a) end
      end
      RetrodexControls.wrap_pictures(klass)
      assert_equal ["Graphics/x"], klass.new("Graphics/x").args
      assert_equal [32, 32], klass.new(32, 32).args
      assert_equal [512, 384], klass.new("Graphics/Controls").args
      assert_equal ["Graphics/Bar"], klass.new("Graphics/Bar").args
    end
    assert_equal [[512, 384], ["Graphics/Bar"]], drawn
  end

  # The ground of the maps in perspective: no hole between two lines, larger
  # towards the bottom of the screen.
  def test_perspective_strips
    cos, sin = Math.cos(1.0), Math.sin(1.0)
    list = RetrodexHM7.strips(384, 224, cos, sin, 480.0, 1.0)
    assert_equal 0, list.first[0] % RetrodexHM7::STRIP
    assert_equal 382, list.last[0]
    list.each_cons(2) do |a, b|
      assert_equal RetrodexHM7::STRIP, b[0] - a[0]
      assert a[1] + a[2] >= b[1] - 1 || a[2] == RetrodexHM7::EXTRA, "hole after line #{a[0]}"
      assert b[3] > a[3]
    end
    assert_in_delta 0, RetrodexHM7.ground(0, cos, sin, 480.0, 1.0)
    assert_nil RetrodexHM7.ground(-10_000, cos, sin, 480.0, 1.0)
  end

  def test_insurgence_buttons
    refute RetrodexInsurgence.game?
    assert_includes RetrodexInsurgence.keys(13), 0x43
    assert_includes RetrodexInsurgence.keys(12), 0x58
    assert_includes RetrodexInsurgence.keys(39), 0x44
    assert_empty RetrodexInsurgence.typing { RetrodexInsurgence.keys(39) }
    assert_includes RetrodexInsurgence.keys(39), 0x44
    assert_nil RetrodexInsurgence.keys(99)
    assert_equal 1, RetrodexInsurgence::ROWS.values.map(&:length).uniq.length
    text = "Hi. (Press C) Don't forget, you can press V to Quicksave!"
    refute_match(/Press C|press V/, RetrodexInsurgence.text(text))
    assert_equal "Hello", RetrodexInsurgence.text("Hello")
    assert_nil RetrodexInsurgence.text(nil)
  end

  def test_insurgence_conditions_read_once
    owner = Struct.new(:on) { def on?(c); on == c; end }
    a, b = owner.new("A"), owner.new("B")
    2.times do
      assert_equal true, RetrodexInsurgence.condition(a, 'on?("A")')
      assert_equal false, RetrodexInsurgence.condition(b, 'on?("A")')
    end
    a.on = "C"
    assert_equal false, RetrodexInsurgence.condition(a, 'on?("A")')
    assert_raises(NameError) { RetrodexInsurgence.condition(a, "notthere?") }
    line = "      return eval($~.post_match)\n"
    assert_includes RetrodexSource.apply(line, RetrodexInsurgence::CONDITION, "test"), "RetrodexInsurgence.condition"
    script = "get_character(0).move_speed=$game_player.move_speed\n$game_map.need_refresh=true\n"
    assert_includes RetrodexInsurgence.event(script), "need_refresh=true if RetrodexInsurgence.again?\n"
    assert_equal "$game_map.need_refresh=true\n", RetrodexInsurgence.event("$game_map.need_refresh=true\n")
    assert_equal 2, 20.times.count { RetrodexInsurgence.again? }
  end

  # The DexNav by buttons: left and right choose, a mouse that moves takes it back.
  def test_insurgence_dexnav
    src = "    mousepos=Mouse::getMousePos\n    prefix=1\n" + "        if Input.releaseex?(Input::LeftMouseKey)\n" * 4
    refute_match(/releaseex/, RetrodexSource.apply(src, RetrodexInsurgence::DEXNAV, "test"))
    pressed = nil
    fake = Module.new do
      const_set(:RIGHT, 6); const_set(:LEFT, 4); const_set(:C, 13); const_set(:LeftMouseKey, 1)
      define_singleton_method(:trigger?) { |k| k == pressed }
      define_singleton_method(:pressex?) { |_| false }
      define_singleton_method(:releaseex?) { |_| false }
    end
    code = SRC[/^\tDEXNAV_PLACES = .*?(?=^\tdef self\.back)/m]
    nav = Module.new
    nav.const_set(:Input, fake)
    nav.module_eval(code)
    places = nav::DEXNAV_PLACES
    assert_equal places[0], nav.dexnav(nil, [5, 5])
    pressed = 6
    assert_equal places[1], nav.dexnav(nil, [5, 5])
    pressed = 13
    assert_equal places[1], nav.dexnav(nil, [5, 5])
    assert nav.dexnav_press?
    pressed = nil
    assert_equal [6, 5], nav.dexnav(nil, [6, 5])
    refute nav.dexnav_press?
  end

  def test_insurgence_mistakes_of_the_game
    out = RetrodexSource.apply("      if opponent.canConfuse?(false)\n", [RetrodexInsurgence::MOVES[0]], "test")
    assert_includes out, "opponent.pbCanConfuse?(attacker,false)"
    shop = "pbPokemonMart([:POKEBALL,:SNOREBALL:,:POTION,:\nSUPERPOTION,:REVIVE\n,:REPEL,:ESCAPEROPE,\n"
    def self.pbPokemonMart(list) list end
    assert_equal %i[POKEBALL SNOREBALL POTION SUPERPOTION REVIVE REPEL ESCAPEROPE], eval(RetrodexInsurgence.event(shop))
    assert_equal "pbWildBattle(PBSpecies::YVELTAL,100,1)", RetrodexInsurgence.event("pbWildBattle(PBSpecies::YVETAL,100,1)")
    good = "pbPokemonMart([:POTION,\n"
    assert_same good, RetrodexInsurgence.event(good)
  end

end

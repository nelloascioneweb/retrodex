# Tests the retrodex-pc section of the preload (Windows app): window size and
# save folder. Run: ruby modules/retrodex-engine/test/retrodex_pc_test.rb
require 'minitest/autorun'

module RetrodexPath
  def self.log(text) = raise(text)
end

module Graphics
  @size = [640, 480]
  @calls = []
  class << self
    attr_reader :calls

    def width = @size[0]
    def height = @size[1]
    def resize_screen(w, h) = @size = [w, h]
    def resize_window(w, h, center = false) = @calls << [:window, w, h, center]
    def scale=(f)
      @calls << [:scale, f]
    end
  end
end

module System
  def self.platform = 'Windows'
  def self.data_directory = 'retrodex/saves'
end

# As in Pokemon Reborn and Desolation.
module RTP
  def self.getSaveFolder
    return ENV['USERPROFILE'] + '/Saved Games/' if System.platform[/Windows/]
    System.data_directory + '/'
  end
end

SOURCE = File.read(File.expand_path('../android/src/main/assets/retrodex/win32_wrap.rb', __dir__), encoding: 'UTF-8')
SECTION = SOURCE[/# >>> retrodex-pc .*?# <<< retrodex-pc/m] or abort 'section not found'

ENV['APPDATA'] = 'C:/Users/x/AppData'
eval(SECTION) # rubocop:disable all
PHONE = [ENV['APPDATA'], Graphics.calls.dup, Graphics.respond_to?(:retrodex_resize_screen)]
Object.send(:remove_const, :RetrodexPC)
$RETRODEX_DESKTOP = true
$RETRODEX_SCREEN = [1920, 1040]
eval(SECTION) # rubocop:disable all

class PcTest < Minitest::Test
  i_suck_and_my_tests_are_order_dependent!

  def test_a_nothing_changes_on_a_phone
    assert_equal ['C:/Users/x/AppData', [], false], PHONE
  end

  def test_b_games_do_not_see_the_users_folders
    RetrodexPC::USER_FOLDERS.each { |k| assert_nil ENV[k] }
  end

  def test_b_reborn_saves_where_retrodex_looks
    assert_equal 'retrodex/saves/', RTP.getSaveFolder
    assert_equal 'Windows', System.platform
  end

  def test_c_the_window_grows_with_the_game_screen
    assert_equal [[:window, 960, 720, true]], Graphics.calls # 640x480 at start
    Graphics.calls.clear
    Graphics.resize_screen(512, 384)
    assert_equal [[:window, 1024, 768, true]], Graphics.calls
    # The engine goes back to 1x even when the size does not change (Reborn).
    Graphics.resize_screen(512, 384)
    assert_equal 2, Graphics.calls.size
  end

  # Old Essentials (Opalo): the preload changes the game screen by itself, with
  # the engine's method taken before this section.
  def test_f_the_preloads_own_change_grows_the_window_too
    section = SOURCE[/^module RetrodexScreen\n.*?^end\n/m] or raise 'section not found'
    Graphics.resize_screen(640, 480)
    eval(section, TOPLEVEL_BINDING) # rubocop:disable all
    screen = Object.const_get(:RetrodexScreen)
    screen.send(:remove_const, :RESIZE)
    screen.const_set(:RESIZE, ->(w, h) { Graphics.instance_variable_set(:@size, [w, h]) })
    $ResizeFactor = 1.0
    Object.const_set(:DEFAULTSCREENWIDTH, 512)
    Object.const_set(:DEFAULTSCREENHEIGHT, 384)
    Graphics.calls.clear
    screen.fit
    assert_equal [[:window, 1024, 768, true]], Graphics.calls
    # Essentials 18 (This Gym of Mine): the same with other names.
    Object.send(:remove_const, :DEFAULTSCREENWIDTH)
    Object.send(:remove_const, :DEFAULTSCREENHEIGHT)
    assert_nil screen.nominal
    Object.const_set(:SCREEN_WIDTH, 480)
    Object.const_set(:SCREEN_HEIGHT, 320)
    assert_equal [480, 320], screen.nominal
  end

  def test_d_only_a_size_chosen_by_the_player_is_applied
    Graphics.calls.clear
    Graphics.scale = 1.0
    Graphics.scale = 1.0
    assert_empty Graphics.calls
    Graphics.scale = 2.0
    assert_equal [[:scale, 2.0]], Graphics.calls
    Graphics.scale = 1.0
    assert_equal 1, Graphics.calls.size
  end

  # Essentials 18 (This Gym of Mine) keeps the engine's method and replaces it.
  def test_g_a_game_with_its_own_resize_screen
    class << Graphics
      alias oldresizescreen resize_screen
      def resize_screen(w, h) = oldresizescreen(w, h)
    end
    Graphics.calls.clear
    Graphics.resize_screen(512, 384)
    assert_equal [[:window, 1024, 768, true]], Graphics.calls
  end

  def test_e_zoom
    assert_equal 1, RetrodexPC.zoom(512, 384, [800, 600])
    assert_equal 1.5, RetrodexPC.zoom(512, 384, [1366, 728])
    assert_equal 4, RetrodexPC.zoom(512, 384, [3840, 2100])
    assert_equal 4, RetrodexPC.zoom(320, 240, [7680, 4300])
    assert_equal 1, RetrodexPC.zoom(512, 384, nil)
  end
end

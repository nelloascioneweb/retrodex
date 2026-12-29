# Tests the retrodex-filter section of the preload: F3 changes the picture filter
# on a computer. The engine is played by the few methods below.
# Run: ruby modules/retrodex-engine/test/retrodex_filter_test.rb
require 'minitest/autorun'
require 'minitest/mock'
require 'tmpdir'

class Color
  def initialize(*) = nil
end

class Bitmap
  attr_reader :gone
  alias disposed? gone
  def initialize(*) = nil
  def fill_rect(*) = nil
  def dispose = @gone = true
end

LIVE = []
class Sprite
  attr_accessor :bitmap, :x, :y, :z, :zoom_x, :zoom_y, :visible
  def initialize(_viewport = nil) = LIVE << self
  def disposed? = !LIVE.include?(self)
  def dispose = LIVE.delete(self)
end

class Viewport
  attr_accessor :z, :visible
  def initialize(*) = LIVE << self
  def disposed? = !LIVE.include?(self)
  def dispose = LIVE.delete(self)
end

module Graphics
  class << self
    attr_accessor :retrodex_filter
    def update = nil
    def snap_to_bitmap = LIVE.grep(Viewport).map(&:visible)
    def width = 1024
    def height = 768
  end
end

module RetrodexScreen
  WIDTH = Graphics.method(:width)
  HEIGHT = Graphics.method(:height)
end

module System
  SAID = []
  def self.puts(text) = SAID << text
end

$held = []
module RetrodexKeysPage
  KEY = ->(k) { $held.include?(k) }
  def self.make(kind, *args) = kind.new(*args)
  def self.set(object, name, *args) = object.send(name, *args)
end

module RetrodexKeysPanel
  GLASS = nil
  MARGIN = 8
  def self.now = $clock
  private_class_method :now
end

module RetrodexControls
  MINT = WHITE = nil
  TOLD = []
  def self.lang = $lang
  def self.frame(*) = nil
  def self.fit_text(_, _, _, _, _, text, *) = TOLD << text
end

SOURCE = File.read(File.expand_path('../android/src/main/assets/retrodex/win32_wrap.rb', __dir__), encoding: 'UTF-8')
$RETRODEX_DESKTOP = true
eval(SOURCE[/# >>> retrodex-filter.*?# <<< retrodex-filter/m]) # rubocop:disable all
RetrodexFilter.run

class FilterTest < Minitest::Test
  def setup
    $clock = 10.0
    $lang = 'en'
    $held = []
    ENV.delete('RETRODEX_FILTER_FILE')
    Graphics.retrodex_filter = 'none'
    RetrodexFilter.close
    %i[@down @off].each { |v| RetrodexFilter.instance_variable_set(v, nil) }
    [LIVE, RetrodexControls::TOLD, System::SAID].each(&:clear)
  end

  def press(key = :F3, frames: 3)
    $held = [key]
    frames.times { Graphics.update }
    $held = []
    Graphics.update
  end

  def test_f3_goes_through_them_all_once_for_each_press
    seen = 5.times.map { press; Graphics.retrodex_filter }
    assert_equal %w[smooth lcd crt none smooth], seen
    assert_equal ['Smooth (xBRZ)', 'Rounds the jagged edges, like a drawing'], RetrodexControls::TOLD.first(2)
    press(:F)
    assert_equal 'smooth', Graphics.retrodex_filter
  end

  def test_one_that_is_not_here_goes_to_the_first
    Graphics.retrodex_filter = 'sharp'
    press
    assert_equal 'smooth', Graphics.retrodex_filter
  end

  def test_it_is_kept_for_the_next_game
    Dir.mktmpdir do |dir|
      ENV['RETRODEX_FILTER_FILE'] = file = File.join(dir, "f\u00eclter.txt")
      2.times { press }
      assert_equal 'lcd', File.read(file)
      ENV['RETRODEX_FILTER_FILE'] = File.join(dir, 'gone', 'filter.txt')
      press
      assert_equal 'crt', Graphics.retrodex_filter, 'it changes all the same'
      assert_match(/not kept/, System::SAID.last)
    end
  end

  def test_the_words_go_away_by_themselves
    press
    assert_equal 2, LIVE.size
    press
    assert_equal 2, LIVE.size, 'the new ones in place of the old'
    $clock += 3
    Graphics.update
    assert_empty LIVE
  end

  def test_the_pictures_a_game_takes_do_not_have_them
    assert_empty Graphics.snap_to_bitmap
    press
    assert_equal [false], Graphics.snap_to_bitmap
    assert_equal [true], LIVE.grep(Viewport).map(&:visible)
  end

  def test_a_game_that_starts_again_has_thrown_them_away
    press
    LIVE.clear
    assert_equal [], Graphics.snap_to_bitmap
    $clock += 3
    Graphics.update
    press
    assert_equal 'lcd', Graphics.retrodex_filter
    assert_empty System::SAID
  end

  def test_never_on_a_phone_nor_with_an_older_engine
    assert RetrodexFilter.available?
    $RETRODEX_DESKTOP = false
    refute RetrodexFilter.available?
    $RETRODEX_DESKTOP = true
    Graphics.stub(:respond_to?, false) { refute RetrodexFilter.available? }
  ensure
    $RETRODEX_DESKTOP = true
  end

  def test_every_language_has_every_text
    assert_equal %w[it en es fr], RetrodexFilter::TEXTS.keys
    RetrodexFilter::TEXTS.each_value do |t|
      assert_equal [:row] + RetrodexFilter::NAMES, t.keys
      assert(RetrodexFilter::NAMES.all? { |n| t[n].size == 2 })
    end
    assert_equal RetrodexFilter::NAMES, RetrodexFilter::SHORT.keys
  end
end

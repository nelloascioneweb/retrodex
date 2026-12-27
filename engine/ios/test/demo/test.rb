# Plays Three Lanterns to the end without the engine: ruby test.rb [picture.ppm]
# With a file name it also writes what the last world picture looks like.
require 'tmpdir'

Color = Struct.new(:red, :green, :blue)
class Bitmap
  attr_reader :width, :height, :rows, :font
  def initialize(width, height)
    @width, @height = width, height
    @font = Struct.new(:size, :color).new
    clear
  end

  def clear
    @rows = Array.new(@height) { Array.new(@width, nil) }
  end

  def fill_rect(x, y, width, height, color)
    raise "outside: #{[x, y, width, height]}" if x < 0 || y < 0 || x + width > @width || y + height > @height
    height.times { |i| @rows[y + i].fill([color.red, color.green, color.blue], x, width) }
  end

  def draw_text(_x, _y, width, _height, text, _align = 0)
    # About half the font's size a letter.
    raise "too long: #{text}" if text.size * @font.size * 0.47 > width
  end
end
Sprite = Struct.new(:x, :y, :z, :bitmap, :visible)
module Graphics
  def self.update
    @frames = @frames.to_i + 1
    raise 'the game does not end' if @frames > 20_000
  end
end
module Input
  B = 12
  C = 13
  def self.update; end
end

game = File.join(__dir__, 'game.rb')
load File.join(__dir__, 'player.rb')
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    load game
    raise 'not finished' unless $lanterns.done && $lanterns.lit.size == 3
    # A save made half way is found again.
    File.binwrite(Lanterns::SAVE, Marshal.dump([5, 4, ['1']]))
    again = Lanterns::Game.new
    raise 'save not loaded' unless [again.x, again.y, again.lit] == [5, 4, ['1']]
    File.binwrite(Lanterns::SAVE, 'broken')
    raise 'broken save' unless Lanterns::Game.new.lit.empty?
  end
end
if ARGV[0]
  rows = $lanterns.instance_variable_get(:@world).bitmap.rows
  File.binwrite(ARGV[0], "P6 640 480 255\n" + rows.flatten.map(&:to_i).pack('C*'))
end
puts 'Three Lanterns: ok'

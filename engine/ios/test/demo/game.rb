# Three Lanterns: a small original game for RPG Maker XP's player (RGSS), made
# for whoever reviews Retrodex without a game at hand. Everything is drawn by
# this script: no pictures, sounds or fonts of others. GPL v3, like Retrodex.
module Lanterns
  TILE = 32
  SAVE = 'Lanterns.rxdata'
  # # wall, T tree, ~ water, . grass, + path, D door, 1-3 lanterns, K keeper,
  # S sign, @ start
  MAP = <<~TEXT.split("\n")
    ####################
    #1..T....D.....T..2#
    #...T....+.....T...#
    #.TTT....+.....TT..#
    #........+.........#
    #..~~~...+...~~~...#
    #..~~~...+...~~~...#
    #........+K........#
    #........+.........#
    #.TT.....@S....TT..#
    #.T..............T.#
    #.T....TTTTT.....T.#
    #......T.3.T.......#
    #......T...........#
    ####################
  TEXT
  SOLID = '#T~KS'
  DARK = Color.new(22, 11, 58)
  VIOLET = Color.new(91, 63, 217)
  MINT = Color.new(124, 255, 196)
  WHITE = Color.new(255, 255, 255)
  GOLD = Color.new(255, 205, 90)
  STEP = { 2 => [0, 1], 4 => [-1, 0], 6 => [1, 0], 8 => [0, -1] }

  def self.find(mark)
    MAP.each_with_index { |row, y| x = row.index(mark); return [x, y] if x }
    nil
  end

  class Game
    attr_reader :x, :y, :lit, :done, :lines

    def initialize
      @x, @y = Lanterns.find('@')
      @lit = []
      @face = 2
      @done = false
      @lines = []
      load_save
      draw_world
      @hero = Sprite.new
      @hero.z = 10
      @hero.bitmap = Bitmap.new(TILE, TILE)
      draw_hero
      place(@x * TILE, @y * TILE)
      make_box
      say(@lit.empty? ? ['Welcome! Light the three lanterns to open the gate.', 'Walk with the pad. Press A next to something.'] : ['Welcome back! Your saved game was loaded.'])
    end

    def solid?(x, y)
      mark = MAP[y][x]
      SOLID.include?(mark) || '123'.include?(mark) || (mark == 'D' && @lit.size < 3)
    end

    def update
      if !@lines.empty?
        next_line if Input.trigger?(Input::C) || Input.trigger?(Input::B)
      elsif Input.trigger?(Input::C)
        act
      elsif STEP[Input.dir4]
        walk(Input.dir4)
      end
    end

    def walk(dir)
      dx, dy = STEP[dir]
      if @face != dir
        @face = dir
        draw_hero
      end
      return if solid?(@x + dx, @y + dy)
      8.times do |i|
        place(@x * TILE + dx * (i + 1) * 4, @y * TILE + dy * (i + 1) * 4)
        Graphics.update
        Input.update
      end
      @x += dx
      @y += dy
      finish if MAP[@y][@x] == 'D'
    end

    def act
      dx, dy = STEP[@face]
      mark = MAP[@y + dy][@x + dx]
      case mark
      when '1', '2', '3' then light(mark)
      when 'K' then say(@lit.size < 3 ? ["Keeper: #{3 - @lit.size} still dark. Look in the corners", 'and behind the trees to the south.'] : ['Keeper: they all shine! The gate is open.'])
      when 'S'
        save
        say(['Game saved. Close the game and open it again:', 'you will start from here.'])
      when 'D' then say(['The gate is closed. Three lanterns must shine.'])
      end
    end

    def light(mark)
      return say(['This lantern is already lit.']) if @lit.include?(mark)
      @lit << mark
      draw_world
      say(@lit.size < 3 ? ["You lit a lantern! #{@lit.size} of 3."] : ['All three lanterns shine.', 'The gate to the north is open!'])
    end

    def finish
      @done = true
      File.delete(SAVE) if File.exist?(SAVE)
      say(['You did it! Thank you for playing Three Lanterns.'])
    end

    private

    def save
      File.open(SAVE, 'wb') { |f| Marshal.dump([@x, @y, @lit], f) }
    end

    def load_save
      return unless File.exist?(SAVE)
      x, y, lit = File.open(SAVE, 'rb') { |f| Marshal.load(f) }
      @x, @y, @lit = x, y, lit
    rescue StandardError
      # A damaged save: a new game.
    end

    def place(px, py)
      @hero.x = px
      @hero.y = py
    end

    def say(lines)
      @lines = lines
      show_line
    end

    def next_line
      @lines = @lines.drop(2)
      show_line
    end

    def show_line
      @box.visible = !@lines.empty?
      return if @lines.empty?
      b = @box.bitmap
      b.clear
      b.fill_rect(0, 0, 600, 96, VIOLET)
      b.fill_rect(4, 4, 592, 88, DARK)
      b.font.size = 22
      b.font.color = WHITE
      @lines.first(2).each_with_index { |line, i| b.draw_text(20, 12 + i * 32, 560, 32, line) }
      b.font.color = MINT
      b.draw_text(540, 60, 40, 28, 'A', 2)
    end

    def make_box
      @box = Sprite.new
      @box.z = 20
      @box.x = 20
      @box.y = 372
      @box.bitmap = Bitmap.new(600, 96)
    end

    def draw_world
      @world ||= Sprite.new
      @world.bitmap ||= Bitmap.new(640, 480)
      MAP.each_with_index { |row, y| row.each_char.with_index { |mark, x| draw_tile(mark, x, y) } }
    end

    def rect(x, y, left, top, width, height, color)
      @world.bitmap.fill_rect(x * TILE + left, y * TILE + top, width, height, color)
    end

    def draw_tile(mark, x, y)
      shade = (x * 7 + y * 13) % 3 * 5
      rect(x, y, 0, 0, 32, 32, Color.new(38 + shade, 92 + shade, 78 + shade))
      case mark
      when '#'
        rect(x, y, 0, 0, 32, 32, Color.new(52, 38, 104))
        rect(x, y, 2, 2, 28, 12, Color.new(78, 60, 146))
        rect(x, y, 2, 17, 28, 12, Color.new(66, 49, 126))
      when '~'
        rect(x, y, 0, 0, 32, 32, Color.new(44, 96, 190))
        rect(x, y, 5 + shade, 9, 12, 2, Color.new(140, 190, 255))
        rect(x, y, 12 - shade / 2, 21, 12, 2, Color.new(140, 190, 255))
      when 'T'
        rect(x, y, 13, 20, 6, 11, Color.new(110, 72, 52))
        rect(x, y, 4, 8, 24, 15, Color.new(24, 122, 84))
        rect(x, y, 8, 2, 16, 14, Color.new(40, 156, 104))
      when '+', '@'
        rect(x, y, 2, 0, 28, 32, Color.new(182, 154, 118))
      when 'S'
        rect(x, y, 14, 16, 4, 14, Color.new(110, 72, 52))
        rect(x, y, 5, 5, 22, 13, Color.new(206, 160, 104))
        rect(x, y, 9, 9, 14, 2, DARK)
        rect(x, y, 9, 13, 10, 2, DARK)
      when 'K'
        person(@world.bitmap, x * TILE, y * TILE, Color.new(200, 90, 130), 2)
      when 'D'
        rect(x, y, 0, 0, 32, 32, Color.new(182, 154, 118))
        if @lit.size < 3
          4.times { |i| rect(x, y, 2 + i * 8, 0, 4, 32, Color.new(60, 50, 80)) }
        else
          rect(x, y, 0, 0, 32, 32, MINT)
        end
      when '1', '2', '3'
        on = @lit.include?(mark)
        rect(x, y, 0, 0, 32, 32, Color.new(120, 130, 80)) if on
        rect(x, y, 14, 18, 4, 13, Color.new(60, 50, 80))
        rect(x, y, 8, 4, 16, 16, Color.new(60, 50, 80))
        rect(x, y, 11, 7, 10, 10, on ? GOLD : DARK)
      end
    end

    def person(bitmap, x, y, coat, face)
      bitmap.fill_rect(x + 8, y + 15, 16, 12, coat)
      bitmap.fill_rect(x + 9, y + 27, 5, 4, DARK)
      bitmap.fill_rect(x + 18, y + 27, 5, 4, DARK)
      bitmap.fill_rect(x + 8, y + 4, 16, 12, Color.new(248, 212, 176))
      bitmap.fill_rect(x + 7, y + 1, 18, face == 8 ? 13 : 6, Color.new(74, 48, 40))
      bitmap.fill_rect(x + 11, y + 9, 3, 3, DARK) if face == 2 || face == 4
      bitmap.fill_rect(x + 18, y + 9, 3, 3, DARK) if face == 2 || face == 6
    end

    def draw_hero
      @hero.bitmap.clear
      person(@hero.bitmap, 0, 0, VIOLET, @face)
    end
  end
end

$lanterns = Lanterns::Game.new
until $lanterns.done && $lanterns.lines.empty?
  Graphics.update
  Input.update
  $lanterns.update
end

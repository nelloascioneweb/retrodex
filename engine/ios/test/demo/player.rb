# Plays Three Lanterns by itself: as RETRODEX_TEST_PRELOAD on a simulator, or
# with test.rb's stand-ins for the engine. It answers the game's questions to
# Input and prints "lanterns test: ..." at each point, "finished" at the end
# (not from at_exit: on iOS the app goes on after a game, without its handlers).
module LanternsPlayer
  MOVES = { 2 => [0, 1], 4 => [-1, 0], 6 => [1, 0], 8 => [0, -1] }
  @frame = 0
  @plan = %w[K 1 S 2 3 D]
  class << self
    def tick
      @frame += 1
      @dir = 0
      @press = false
      game = $lanterns or return
      if game.done && !@told
        @told = true
        note('finished')
      end
      if game.lines.any?
        @press = (@frame % 45).zero?
        return
      end
      return if game.done || @plan.empty?
      note("#{@acted} done, lit #{game.lit.size}") if @acted
      @acted = nil
      goal = Lanterns.find(@plan.first)
      if @plan.first == 'D'
        @dir = way(game, goal, true)
      elsif (game.x - goal[0]).abs + (game.y - goal[1]).abs == 1
        @dir = MOVES.key([goal[0] - game.x, goal[1] - game.y])
        if @facing == @dir # turned in the frame before
          @dir = 0
          @press = true
          @acted = @plan.shift
          @facing = nil
        else
          @facing = @dir
        end
      else
        @dir = way(game, goal, false)
      end
    end

    # First step of the shortest way to the goal, or to a place next to it.
    def way(game, goal, onto)
      from = [game.x, game.y]
      seen = { from => 0 }
      queue = [from]
      until queue.empty?
        x, y = queue.shift
        return seen[[x, y]] if onto ? [x, y] == goal : (x - goal[0]).abs + (y - goal[1]).abs == 1
        MOVES.each do |dir, (dx, dy)|
          spot = [x + dx, y + dy]
          next if seen[spot] || game.solid?(*spot)
          seen[spot] = seen[[x, y]].zero? ? dir : seen[[x, y]]
          queue << spot
        end
      end
      raise "no way to #{goal}"
    end

    def note(text)
      $stdout.puts "lanterns test: #{text}"
      $stdout.flush
    end
    attr_reader :dir, :press
  end
end

module Input
  class << self
    alias lanterns_update update
    def update(*args)
      lanterns_update(*args)
      LanternsPlayer.tick
    end

    def dir4
      LanternsPlayer.dir.to_i
    end

    def trigger?(key)
      key == Input::C && LanternsPlayer.press ? true : false
    end
  end
end

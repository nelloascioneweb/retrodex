# Tests for the speed line in the log (win32_wrap.rb, section retrodex-speed-log).
# Run: ruby modules/retrodex-engine/test/retrodex_speed_log_test.rb
require "minitest/autorun"
require "minitest/mock"
require "json"
require "tmpdir"
require "fileutils"

module System
  LOG = []
  def self.puts(s) LOG << s.to_s end
end
module Graphics
  def self.frame_rate; 40; end
  def self.update; :done; end
  def self.transition(frames = 8, *) = frames
end

module RetrodexSpeed
  class << self
    attr_accessor :speed
  end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-speed-log.*?^# <<< retrodex-speed-log$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)
RetrodexSpeedLog.run

class RetrodexSpeedLogTest < Minitest::Test
  def setup
    System::LOG.clear
    RetrodexSpeed.speed = 1
    RetrodexSpeedLog.instance_eval { @last = nil; @times = Hash.new(0); @parts = {}; @frames = @late = @late_gc = 0; @time = @scripts = @longest = @longest_gc = 0.0 }
  end

  # seconds of play at that speed, with that time in the scripts.
  def play(seconds, fps, scripts, from = 100.0)
    (seconds * fps).to_i.times { |i| t = from + i / fps.to_f; RetrodexSpeedLog.frame(t + scripts - 1.0 / fps, t) }
  end

  def test_slow_game_is_noted
    play(61, 20, 0.03)
    assert_equal ["[Retrodex] slow: 20 of 40 frames per second, scripts 30.0 ms a frame"], System::LOG
  end

  def test_good_speed_says_nothing
    play(200, 40, 0.01)
    assert_empty System::LOG
  end

  def test_only_at_1x
    RetrodexSpeed.speed = 3
    play(61, 20, 0.03)
    assert_empty System::LOG
  end

  def test_at_most_once_a_minute
    play(185, 20, 0.03)
    assert_equal 3, System::LOG.size
  end

  def test_time_away_does_not_count
    play(50, 40, 0.01)
    play(50, 40, 0.01, 5000.0)
    assert_empty System::LOG
  end

  # A minute at full speed with a jerk every ten seconds, half of them while
  # Ruby freed memory.
  def test_jerks_at_full_speed_are_noted
    gc = 0.0
    RetrodexSpeedLog.stub(:gc_time, -> { gc }) do
      t = 100.0
      2500.times do |i|
        t += i % 400 == 399 ? 0.12 : 0.025
        gc += 0.08 if i % 800 == 799
        RetrodexSpeedLog.frame(t - 0.01, t)
      end
    end
    assert_equal ["[Retrodex] late frames: 5 in a minute, the longest 120 ms; 2 while Ruby freed memory, to 80 ms"], System::LOG
  end

  def test_walking_is_noted_after_a_few_steps
    RetrodexSpeedLog.stub(:doing, :walking) do
      play(30, 30, 0.03)
    end
    assert_equal ["[Retrodex] walking: 30 of 40 frames per second, scripts 30.0 ms a frame (most 30, engine 3); 0 of 300 late, 0 by the scripts"] * 2, System::LOG
  end

  def test_a_battle_is_noted
    RetrodexSpeedLog.stub(:doing, :battle) do
      play(30, 40, 0.01)
    end
    assert_equal ["[Retrodex] battle: 40 of 40 frames per second, scripts 10.0 ms a frame (most 10, engine 15); 0 of 600 late, 0 by the scripts"], System::LOG
  end

  class ::Scene_Map; end
  class ::PokeBattle_Battle
    def pbStartBattle(lose = false) = [lose, RetrodexSpeedLog.doing]
  end

  # The session's file (RetrodexSpeedReport), for a game that runs like this.
  def report(on: "%2Fgames%2FA")
    Dir.mktmpdir do |dir|
      before = ENV["RETRODEX_PRELOAD"]
      ENV["RETRODEX_PRELOAD"] = File.join(dir, "win32_wrap.ota.rb")
      $RETRODEX_SPEED_REPORT = on
      RetrodexSpeedReport.instance_eval { @on = !on.to_s.empty?; @all = self::NONE.dup; @warm = @since = 0.0; @file = @saved = nil }
      yield(-> { Dir[File.join(dir, "reports", "*")].sort })
    ensure
      ENV["RETRODEX_PRELOAD"] = before
      RetrodexSpeedReport.instance_eval { @on = false }
    end
  end

  def test_the_session_goes_in_a_file
    report do |files|
      RetrodexSpeedLog.stub(:doing, :battle) { play(12, 40, 0.01) }
      t = 112.0
      RetrodexSpeedLog.stub(:doing, :walking) do
        2600.times { |i| t += i % 1000 == 999 ? 1.8 : i % 500 == 499 ? 0.1 : 0.025; RetrodexSpeedLog.frame(t, t) }
      end
      assert_equal 1, files.call.size
      r = JSON.parse(File.read(files.call[0]))
      assert_match(/\Aspeed-\d+\.json\z/, File.basename(files.call[0]))
      assert_equal ["speed", "%2Fgames%2FA", 40], r.values_at("kind", "game", "target")
      assert_equal [2, 2], r.values_at("late", "stalls")
      assert_in_delta 60, r["seconds"], 0.2
      assert_equal r["frames"], r["walk_frames"] + r["battle_frames"]
      assert_in_delta 2, r["battle_seconds"], 0.2
    end
  end

  def test_nothing_is_written_when_the_player_said_no
    report(on: nil) do |files|
      play(200, 40, 0.01)
      assert_empty files.call
    end
  end

  def test_a_part_already_sent_does_not_count_twice
    report do |files|
      play(71, 40, 0.01)
      first = JSON.parse(File.read(files.call[0]))["frames"]
      File.delete(files.call[0])
      play(60, 20, 0.01, 171.0)
      second = JSON.parse(File.read(files.call[0]))
      assert_in_delta 2400, first, 5
      assert_in_delta 1200, second["frames"], 45
    end
  end

  def test_time_in_the_background_and_a_fast_game_do_not_count
    report do |files|
      play(40, 40, 0.01)
      play(29, 40, 0.01, 5000.0)
      RetrodexSpeed.speed = 2
      play(60, 40, 0.01, 6000.0)
      assert_empty files.call
    end
  end

  def test_only_a_few_old_files_stay
    report do |files|
      Dir.mkdir(dir = File.join(File.dirname(ENV["RETRODEX_PRELOAD"]), "reports"))
      7.times { |i| File.write(File.join(dir, "speed-100#{i}.json"), "{}") }
      File.write(File.join(dir, "1700000000000-ab.json"), "{}")
      play(71, 40, 0.01)
      names = files.call.map { |f| File.basename(f) }
      assert_equal %w[1700000000000-ab.json speed-1003.json speed-1004.json speed-1005.json speed-1006.json], names.first(5)
      assert_equal 6, names.size
    end
  end

  # A disk that is full, a folder that is not there: the game goes on.
  def test_a_file_that_cannot_be_written_stops_nothing
    report do
      ENV["RETRODEX_PRELOAD"] = "/nowhere/at/all.rb"
      play(200, 40, 0.01)
      assert_equal 1, System::LOG.size
    end
  end

  def test_a_fade_is_not_a_stall
    RetrodexSpeedLog.frame(99.9, 100.0)
    assert_equal 20, Graphics.transition(20)
    assert_nil RetrodexSpeedLog.instance_variable_get(:@last)
  end

  def test_knows_a_battle_from_the_map
    $scene = Scene_Map.new
    $game_player = Struct.new(:moving?).new(true)
    assert_equal :walking, RetrodexSpeedLog.doing
    assert_equal [true, :battle], PokeBattle_Battle.new.pbStartBattle(true)
    assert_equal :walking, RetrodexSpeedLog.doing
  ensure
    $scene = $game_player = nil
  end

  def test_update_still_answers_when_the_game_wraps_it
    class << Graphics
      alias_method :game_update, :update
      def update; game_update; end
    end
    assert_equal :done, Graphics.update
  end
end

# A game that closes after a battle, seen at the next start.
class RetrodexAfterBattleTest < Minitest::Test
  A = RetrodexAfterBattle

  def setup
    RetrodexSpeed.speed = 1
    @dir = Dir.mktmpdir
    @note = File.join(@dir, ".after-battle")
    A.instance_eval { @closing = nil }
    A.start(@dir)
  end

  def teardown
    A.forget
    A.instance_eval { @on = nil }
    RetrodexSpeedLog.battle = false
    FileUtils.remove_entry(@dir)
  end

  def sent = Dir[File.join(@dir, "*.json")].map { |f| JSON.parse(File.read(f)) }

  def after(seconds) = A.frame(RetrodexSpeedLog.now + seconds)

  def test_all_well_leaves_nothing
    RetrodexSpeedLog.battle = true
    assert File.file?(@note)
    after(300) # a long battle
    assert File.file?(@note)
    RetrodexSpeedLog.battle = false
    after(5)
    assert File.file?(@note)
    after(16)
    refute File.file?(@note)
    A.start(@dir)
    assert_empty sent
  end

  def test_closed_by_the_system_is_sent_once
    RetrodexSpeedLog.battle = true
    RetrodexSpeedLog.battle = false
    after(1)
    2.times { A.start(@dir) }
    assert_equal 1, sent.size
    assert_equal "native", sent[0]["kind"]
    assert_equal "After a battle the game was closed without a word", sent[0]["message"]
    assert_equal Dir.pwd, sent[0]["game_path"]
    assert_match(/battle over for .* s, scene .*, speed 1x\nmemory \d+ MB/, sent[0]["log_tail"])
  end

  def test_exit_of_the_game_says_where
    RetrodexSpeedLog.battle = true
    assert_raises(SystemExit) { exit }
    A.left(nil)
    A.start(@dir)
    assert_equal "After a battle the game closed itself", sent[0]["message"]
    assert_match(/exit called:\n.*speed_log_test/, sent[0]["log_tail"])
  end

  def test_the_player_who_leaves_is_not_reported
    RetrodexSpeedLog.battle = true
    A.left(SystemExit.new(0, " ")) # as the engine says it
    refute File.file?(@note)
  end

  def test_exit_far_from_a_battle_is_not_reported
    assert_raises(SystemExit) { exit }
    refute File.file?(@note)
  end

  def test_other_games_and_systems_keep_no_note
    A.instance_eval { @on = nil }
    A.run(@dir) # this computer is not Android
    RetrodexSpeedLog.battle = true
    refute File.file?(@note)
  end

  def test_quotes_and_lines_in_the_note
    assert_equal "a\"b\\c\nd", JSON.parse("[#{A.quote("a\"b\\c\nd")}]")[0]
  end
end

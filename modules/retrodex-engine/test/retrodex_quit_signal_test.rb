# Android asks a slow app what it is doing with SIGQUIT: the game goes on.
#   ruby modules/retrodex-engine/test/retrodex_quit_signal_test.rb
require 'minitest/autorun'
require 'open3'
require 'rbconfig'

class QuitSignalTest < Minitest::Test
	PRELOAD = File.expand_path('../android/src/main/assets/retrodex/win32_wrap.rb', __dir__)
	PART = File.read(PRELOAD)[/# >>> retrodex-quit-signal.*?# <<< retrodex-quit-signal/m] or raise 'part not found'
	SIGNAL = "Process.kill('QUIT', Process.pid); sleep 0.3; puts 'still playing'"

	def play(code) = Open3.capture2e(RbConfig.ruby, '-e', code)

	def test_the_game_goes_on
		out, status = play("#{PART}\n#{SIGNAL}")
		assert status.success?, out
		assert_equal "still playing\n", out
	end

	def test_without_it_the_game_closes
		out, status = play(SIGNAL)
		refute status.success?
		refute_includes out, 'still playing'
	end
end

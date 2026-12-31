# frozen_string_literal: false
# ruby modules/retrodex-engine/test/retrodex_after_error_test.rb
require 'minitest/autorun'
WRAP = File.read(ENV['WRAP'] || File.join(__dir__, '../android/src/main/assets/retrodex/win32_wrap.rb'), encoding: 'UTF-8').delete("\r")
eval(WRAP[/^module RetrodexAfterError\n.*?^end\n/m])
module Fix; end
Fix.module_eval(WRAP[/^\tdef self\.fix_after_error.*?^\tend\n/m])

class AfterErrorTest < Minitest::Test
  GAME = "def pbCriticalCode\n  begin\n    yield\n  rescue Exception\n    e = $!\n      logError(e, display: true)\n      if e.is_a?(Hangup)\n        ret = 2\n        raise Reset.new\n      end\n  end\nend\n"
  def test_changes_only_that_line
    out = Fix.fix_after_error(GAME)
    assert_includes out, 'if e.is_a?(Hangup) || RetrodexAfterError.title?'
    assert_equal GAME.lines.size, out.lines.size
    assert_nil Fix.fix_after_error("def other\nend\n")
    # Reborn's: the game closes there, nothing to change and nothing to say.
    assert_nil Fix.fix_after_error(GAME.sub('logError(e, display: true)', 'pbPrintException(e)'))
  end

  def test_second_error_within_a_minute_stays
    $retrodex_error_at = nil
    assert RetrodexAfterError.title?
    refute RetrodexAfterError.title?
    $retrodex_error_at -= 61
    assert RetrodexAfterError.title?
  end
end

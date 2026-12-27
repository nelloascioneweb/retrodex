# Tests for the online requests without a network (win32_wrap.rb, section
# retrodex-offline). Run: ruby modules/retrodex-engine/test/retrodex_offline_test.rb
require "minitest/autorun"

module System
  LOG = []
  def self.puts(s) LOG << s.to_s end
end

# As the engine has them: MKXPError is no StandardError.
class MKXPError < Exception; end
module HTTPLite
  def self.get(url, headers = nil)
    raise MKXPError, "Could not establish connection" if url.include?("nowhere")
    raise ArgumentError, "url" if url.empty?
    { status: 200, body: url, headers: headers }
  end

  def self.post(url, data) get(url, data) end
  def self.post_body(url, body, type) get(url, type) end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
eval(File.read(PRELOAD)[/^# >>> retrodex-offline.*?^# <<< retrodex-offline$/m] || raise("section not found"), TOPLEVEL_BINDING, PRELOAD)
RetrodexOffline.run

class RetrodexOfflineTest < Minitest::Test
  def setup() System::LOG.clear end

  def test_a_plain_rescue_catches_it
    [-> { HTTPLite.get("http://nowhere") },
     -> { HTTPLite.post("http://nowhere", {}) },
     -> { HTTPLite.post_body("http://nowhere", "x", "y") }].each do |request|
      assert_equal "", (request.call rescue "")
    end
    assert_equal 3, System::LOG.size
    refute(System::LOG.any? { |l| l.include?("nowhere") })
  end

  def test_a_rescue_by_name_catches_it_too
    said = begin
      HTTPLite.get("http://nowhere")
    rescue MKXPError => e
      e.message
    end
    assert_equal "Could not establish connection", said
  end

  def test_other_errors_and_answers_stay_as_they_are
    assert_raises(ArgumentError) { HTTPLite.get("") }
    assert_equal({ status: 200, body: "http://a", headers: 1 }, HTTPLite.get("http://a", 1))
    refute_operator MKXPError, :===, RuntimeError.new
    assert_operator MKXPError, :===, MKXPError.new
    assert_empty System::LOG
  end
end

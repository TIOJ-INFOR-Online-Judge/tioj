require "test_helper"

class JudgeServerTest < ActiveSupport::TestCase
  test "key is required" do
    [nil, "", " "].each { |key| assert_not JudgeServer.new(name: "Judge", key: key).valid? }
    assert JudgeServer.new(name: "Judge", key: "judge-server-test-key").valid?
    assert_raises(ActiveRecord::NotNullViolation) { JudgeServer.new(name: "Judge").save!(validate: false) }
  end
end

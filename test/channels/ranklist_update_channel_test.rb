require "test_helper"

class RanklistUpdateChannelTest < ActionCable::Channel::TestCase
  setup do
    stub_connection current_user: nil, single_contest: nil
  end

  test "rejects nonexistent contest id without raising" do
    subscribe id: -1
    assert subscription.rejected?
    assert_no_streams
  end
end

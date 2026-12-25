require "test_helper"

class RanklistUpdateChannelTest < ActionCable::Channel::TestCase
  test "unknown contests are rejected" do
    [nil, users(:userOne), users(:adminOne)].each do |user|
      stub_connection current_user: user, single_contest: nil
      subscribe id: Contest.maximum(:id) + 1
      assert subscription.rejected?
      assert_no_streams
    end
  end
end

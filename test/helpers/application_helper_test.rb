require "test_helper"

class ApplicationHelperTest < ActionView::TestCase
  test "ratio_text of nothing is a dash" do
    assert_equal ["-", "0.0%", "33.3%"], [[0, 0], [0, 3], [1, 3]].map { |ac, all| ratio_text(ac, all) }
  end
end

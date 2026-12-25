require "application_system_test_case"

class ContestDashboardTest < ApplicationSystemTestCase
  test "rows with equal leading keys are ordered by key length" do
    visit dashboard_contest_path(contests(:one))
    assert_equal [-1, 1, 0], page.evaluate_script("[[1].compare([1, 2]), [1, 2].compare([1]), [1].compare([1])]")
  end
end

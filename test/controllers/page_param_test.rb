require "test_helper"

class PageParamTest < ActionDispatch::IntegrationTest
  test "invalid page numbers show the first page" do
    ["0", "-5", "abc", ["3"], { a: "3" }].each do |page|
      get users_path, params: { page: }
      assert_select "title", /\AUsers - Page 1 \|/
      assert_select "tbody tr:first-child td:first-child", "1"
    end
  end

  test "pages past the end are empty or refused" do
    [users_path, submissions_path].product([[2, 200], [2**31 - 1, 200], [2**31, 422]]).each do |path, (page, status)|
      get path, params: { page: }
      assert_response status
    end
  end
end

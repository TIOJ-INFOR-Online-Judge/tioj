require "test_helper"

class UsersControllerTest < ActionDispatch::IntegrationTest
  test "show hides non-public problems from non-admins" do
    user = users(:userOne)
    public_problem = problems(:one)
    invisible_problem = problems(:invisible)

    get user_path(user)
    assert_response :success
    assert_includes response.body, problem_submissions_path(public_problem, filter_user_id: user.id)
    assert_not_includes response.body, problem_submissions_path(invisible_problem, filter_user_id: user.id)
  end

  test "show displays non-public problems to admins" do
    user = users(:userOne)
    invisible_problem = problems(:invisible)
    sign_in users(:adminOne)

    get user_path(user)
    assert_response :success
    assert_includes response.body, problem_submissions_path(invisible_problem, filter_user_id: user.id)
  end

  test "show renders cleanly when user has never signed in" do
    user = users(:userOne)
    user.update_columns(last_sign_in_at: nil)

    get user_path(user)
    assert_response :success
    assert_includes response.body, "Last sign in: -"
  end
end

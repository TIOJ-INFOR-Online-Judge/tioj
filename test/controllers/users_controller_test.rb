require "test_helper"

class UsersControllerTest < ActionDispatch::IntegrationTest
  setup do
    @original_settings = Rails.configuration.x.settings
    Rails.configuration.x.settings = @original_settings.merge(old_submission_views: true)
    Rails.application.reload_routes!
    @user = users(:userOne)
    sign_in @user

    @wa_submission, @tle_submission = %w[WA TLE].map do |verdict|
      submission = submissions(:ac).dup
      submission.update!(result: verdict, score: 0)
      submission.create_old_submission!(problem: submission.problem, result: "AC", score: 100)
      submission
    end
  end

  teardown do
    Rails.configuration.x.settings = @original_settings
    Rails.application.reload_routes!
  end

  test "failed rejudges do not reveal the range of problem ids" do
    get changed_submissions_user_path(@user)
    assert_select "#filter_problem[min='1']:not([max])", 1
  end

  test "failed rejudge problems do not reveal hidden problems" do
    hidden = insert_hidden_problems(50)
    visible = problems(:one).dup
    visible.save!
    submission = @wa_submission.attributes.except("id")
    old_submission = @wa_submission.old_submission.attributes.except("id")
    (hidden + [visible.id]).each do |id|
      Submission.insert!(submission.merge("problem_id" => id))
      OldSubmission.insert!(old_submission.merge("problem_id" => id, "submission_id" => Submission.maximum(:id)))
    end

    get changed_problems_user_path(@user)
    assert_equal [visible.id.to_s], css_select("tbody tr td:first-child").map(&:text)
    assert_select ".pagination", 0

    sign_in users(:adminOne)
    get changed_problems_user_path(@user)
    assert_select "tbody tr", 50
    assert_select ".pagination"
  end

  test "profile shows visible problems with non-contest results" do
    user = users(:userTwo)
    user.update!(last_sign_in_at: Time.now)
    user.submissions.destroy_all
    solved, tried, contest_solved, hidden = %i[one one one invisible].map.with_index(1) { |name, id| problems(name).dup.tap { |x| x.update!(id:) } }
    [[solved, "AC"], [solved, "WA"], [tried, "WA"], [hidden, "AC"], [contest_solved, "AC", contests(:four)]].each do |problem, result, contest|
      submissions(:ac).dup.update!(user: user, problem: problem, result: result, contest: contest)
    end
    visible = [solved, tried, contest_solved, problems(:one)]

    [[user, visible, [solved]], [users(:userThree), visible, [solved]],
     [users(:adminOne), Problem.order(:id).to_a, [solved, hidden]]].each do |viewer, listed, accepted|
      sign_in viewer
      get user_path(user)
      assert_response :success
      assert_equal listed.map { |x| x.id.to_s }, css_select(".col-md-8 tbody a").map(&:text)
      assert_equal accepted.map { |x| x.id.to_s }, css_select(".col-md-8 a.text-success").map(&:text)
      assert_equal [tried.id.to_s], css_select(".col-md-8 a.text-warning").map(&:text)
      assert_equal [accepted.size.to_s, "1"], css_select(".col-md-4 table:first-of-type td:nth-child(2)").first(2).map(&:text)
    end
  end

  test "profile of a user who has never signed in" do
    get user_path(users(:userTwo))
    assert_response :success
    assert_match "Last sign in: never", response.body
  end

  test "malformed filters of failed rejudges do not raise" do
    [{ a: { b: "WA" } }, [{ a: "WA" }]].each { |value| assert_equal [], failed_rejudges(filter_status: value) }
    ["0", "-1", "abc", "9" * 40, ["1"], { a: "1" }].each do |value|
      sign_in @user
      get changed_submissions_user_path(@user), params: { problem_id: value }
      assert_response :not_found, value.inspect
    end
  end

  test "links to pages of the current user keep the path" do
    get "/current_user/changed_problems"
    assert_redirected_to changed_problems_user_path(@user)
    get "/current_user/a/%E4%B8%AD%25"
    assert_redirected_to "/users/userOne/a/%E4%B8%AD%25"
  end

  private

  def failed_rejudges(**params)
    get changed_submissions_user_path(@user), params: params
    assert_response :success
    Submission.find(css_select("tbody tr td:first-child").map { |cell| cell.text.to_i })
  end
end

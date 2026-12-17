require "test_helper"

class SubmissionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Submission.all.each do |sub|
      sub.generate_subtask_result
      sub.save
    end
    @submission = submissions(:ac)
    @submission_invisible = submissions(:invisible)
    @problem = problems(:one)
    @contest_four = contests(:four) # Contest allowing team registration
    @user_one = users(:userOne)
    @user_two = users(:userTwo)
    @user_three = users(:userThree)
    @team_one = teams(:one) # Team with userOne and userTwo

    @team_submission_one = submissions(:team_submission_one)
    @team_submission_two = submissions(:team_submission_two)
  end

  test "should get index" do
    get submissions_url
    assert_response :success
    get problem_submissions_url(@problem)
    assert_response :success
  end

  test "guest can view running contest submissions with selected filters" do
    compiler = compilers(:c99)
    get contest_submissions_url(@contest_four)
    assert_response :success

    get contest_submissions_url(@contest_four), params: {
      filter_status: ['WA'], filter_compiler: [compiler.id.to_s]
    }
    assert_response :success
    assert_select '#filter_status option[selected][value="WA"]', count: 1
    assert_select "#filter_compiler option[selected][value='#{compiler.id}']", count: 1
    assert_select 'table.table', count: 1
    assert_select 'table.table tbody tr', count: 0
  end

  test "should get submission" do
    get submission_url(@submission)
    assert_response :success
  end

  test "successful submission with an empty message hides the compilation message card" do
    sign_in users(:userOne)
    @submission.update!(message: "")

    get submission_url(@submission)

    assert_response :success
    assert_select '#ce-message.d-none', count: 1
  end

  test "submission visibility should be correct" do
    get submission_url(@submission_invisible)
    assert_response :missing

    sign_in users(:userOne)
    get submission_url(@submission_invisible)
    assert_response :missing
    sign_out :user

    sign_in users(:adminOne)
    get submission_url(@submission_invisible)
    assert_response :success
  end

  test "should create submission" do
    post problem_submissions_url(@problem), params: {submission: {
      compiler_id: compilers(:c99).id,
      code_content_attributes: {code: "somecode"}
    }}
    assert_login_needed

    sign_in users(:userOne)
    assert_difference(["Submission.count", "SubmissionSubtaskResult.count", "CodeContent.count"]) do
      post problem_submissions_url(@problem), params: {submission: {
        compiler_id: compilers(:c99).id,
        code_content_attributes: {code: "somecode"}
      }}
    end
    assert_response :redirect
    assert_match /\/submissions\/[0-9]+/, @response.redirect_url
  end

  test "should get edit" do
    sign_in users(:adminOne)
    get edit_submission_url(@submission)
    assert_response :success
  end

  test "should update submission" do
    sign_in users(:adminOne)
    code = "anothercode"
    patch submission_url(@submission), params: {submission: {
      compiler_id: compilers(:c99).id,
      code_content_attributes: {code: code, id: @submission.code_content_id}
    }}
    @submission.reload
    assert_response :redirect
    assert_equal @submission.code_content.code, code
    assert_equal @submission.code_length, code.length
    assert_match /\/submissions\/[0-9]+/, @response.redirect_url
  end

  test "should destroy submission" do
    sign_in users(:adminOne)
    assert_difference("Submission.count", -1) do
      delete submission_url(@submission)
    end
    assert_response :redirect
  end

  test "normal user should not edit submission" do
    sign_in users(:userOne)

    patch submission_url(@submission), params: {submission: {
      compiler_id: compilers(:c99).id,
      code_content_attributes: {code: "code", id: @submission.code_content_id}
    }}
    assert_no_permission
  end

  test "should allow team members to view each other's submissions" do
    # userOne should be able to view userTwo's submission
    sign_in @user_one
    get submission_url(@team_submission_two)
    assert_redirected_to contest_submission_url(@contest_four, @team_submission_two)
    sign_out :user

    # userTwo should be able to view userOne's submission
    sign_in @user_two
    get submission_url(@team_submission_one)
    assert_redirected_to contest_submission_url(@contest_four, @team_submission_one)
    sign_out :user
  end

  test "should not allow non-team members to view submissions" do
    # userThree (not in team_one) should not be able to view userOne's submission
    sign_in @user_three
    get submission_url(@team_submission_one)
    assert_response :not_found
  end

  test "should show team members submissions in index" do
    sign_in @user_one
    get contest_submissions_url(@contest_four)
    assert_response :success
    assert_select "td", { text: @user_one.nickname, count: 1 }
    assert_select "td", { text: @user_two.nickname, count: 1 }
    assert_select "td", { text: @user_three.nickname, count: 0 } # Ensure userThree's submission is not visible
    sign_out :user

    sign_in @user_two
    get contest_submissions_url(@contest_four)
    assert_response :success
    assert_select "td", { text: @user_one.nickname, count: 1 }
    assert_select "td", { text: @user_two.nickname, count: 1 }
    assert_select "td", { text: @user_three.nickname, count: 0 } # Ensure userThree's submission is not visible
    sign_out :user
  end

  test "should not show non-team members submissions in index" do
    sign_in @user_three
    get contest_submissions_url(@contest_four)
    assert_response :success
    assert_select "td", { text: @user_one.nickname, count: 0 } # userOne's submission should not be visible
    assert_select "td", { text: @user_two.nickname, count: 0 } # userTwo's submission should not be visible
    assert_select "td", { text: @user_three.nickname, count: 1 }
  end

  test "team submission cooldown" do
    sign_in @user_one
    assert_submission_cd(@problem, @contest_four, accepted: true)
    sign_out :user

    sign_in @user_two
    assert_submission_cd(@problem, @contest_four, accepted: false)
    assert_redirected_to submissions_path

    travel @contest_four.cd_time + 1

    assert_difference(["SubmissionSubtaskResult.count", "CodeContent.count"]) do
      assert_submission_cd(@problem, @contest_four, accepted: true)
    end
  end

  test "team cooldown follows contest registrations, not current team membership" do
    TeamUserJoint.where(team: @team_one, user: @user_two).delete_all
    TeamUserJoint.new(team: @team_one, user: @user_three).save!(validate: false)
    ContestRegistration.create!(contest: @contest_four, user: @user_three, approved: true)

    sign_in @user_one
    assert_submission_cd(@problem, @contest_four, accepted: true)
    sign_out :user

    sign_in @user_three
    assert_submission_cd(@problem, @contest_four, accepted: true)
    sign_out :user

    sign_in @user_two
    assert_submission_cd(@problem, @contest_four, accepted: false)
  end

  test "removed member still sees team submissions in the contest" do
    TeamUserJoint.where(team: @team_one, user: @user_two).delete_all
    sign_in @user_two
    get raw_contest_submission_url(@contest_four, @team_submission_one)
    assert_response :success
  end

  test "new and create without problem return 400" do
    sign_in @user_one
    get new_submission_url
    assert_response :bad_request
    sign_in @user_one
    post submissions_url, params: {submission: {compiler_id: compilers(:c99).id, code_content_attributes: {code: "x"}}}
    assert_response :bad_request
  end

  test "username filter escapes LIKE wildcards" do
    assert_not_equal 0, Submission.where(user_id: @user_one.id, contest_id: nil).count
    get submissions_url, params: {filter_username: 'user%'}
    assert_response :success
    assert_select "td", text: @user_one.nickname, count: 0
    get submissions_url, params: {filter_username: @user_one.username}
    assert_select "td", text: @user_one.nickname
  end

  test "failed submission does not consume cooldown" do
    @problem.update_column(:code_length_limit, 3)
    sign_in @user_one
    params = ->(code) { {submission: {compiler_id: compilers(:c99).id, code_content_attributes: {code: code}}} }
    assert_no_difference("Submission.count") { post problem_submissions_url(@problem), params: params.("toolongcode") }
    assert_difference("Submission.count") { post problem_submissions_url(@problem), params: params.("ok") }
  end

  test "contest and non-contest cooldowns are separate" do
    sign_in @user_one
    assert_submission_cd(@problem, accepted: true)
    assert_submission_cd(@problem, @contest_four, accepted: true)
    assert_submission_cd(@problem, accepted: false)
    assert_submission_cd(@problem, @contest_four, accepted: false)
  end

  test "non-contest cooldown follows settings" do
    settings = Rails.configuration.x.settings
    Rails.configuration.x.settings = settings.merge(submission_cd_time: 30)
    sign_in @user_one
    assert_submission_cd(@problem, accepted: true)
    travel 20.seconds
    assert_submission_cd(@problem, accepted: false)
    travel 11.seconds
    assert_submission_cd(@problem, accepted: true)
  ensure
    Rails.configuration.x.settings = settings
  end

  test "cooldowns are separate per contest" do
    other = contests(:one)
    other.update_columns(start_time: 1.day.ago, end_time: 1.day.from_now)
    other.problems << @problem
    sign_in @user_one
    assert_submission_cd(@problem, @contest_four, accepted: true)
    assert_submission_cd(@problem, other, accepted: true)
  end

  test "per-problem contest cooldown" do
    other = problems(:contest_only)
    sign_in @user_one
    assert_submission_cd(@problem, @contest_four, accepted: true)
    assert_submission_cd(other, @contest_four, accepted: false)
    @contest_four.update!(cd_per_problem: true)
    assert_submission_cd(other, @contest_four, accepted: true)
    assert_submission_cd(@problem, @contest_four, accepted: false)
  end

  test "filter_status with nested param does not error" do
    get submissions_url, params: {filter_status: {a: {b: "c"}}}
    assert_response :success
  end

  private

  def code_params
    {submission: {compiler_id: compilers(:c99).id, code_content_attributes: {code: "somecode"}}}
  end

  def assert_submission_cd(problem, contest = nil, accepted:)
    url = contest ? contest_problem_submissions_url(contest, problem) : problem_submissions_url(problem)
    assert_difference("Submission.count", accepted ? 1 : 0) { post url, params: code_params }
    if accepted
      assert_equal "Submission was successfully created.", flash[:notice]
    else
      assert_includes flash[:alert], "CD time"
    end
  end
end

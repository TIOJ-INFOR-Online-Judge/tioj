require "test_helper"

class OldSubmissionViewsTest < ActionDispatch::IntegrationTest
  setup do
    @previous = Rails.configuration.x.settings
    Rails.configuration.x.settings = @previous.merge(old_submission_views: true)
    Rails.application.reload_routes!
    @contest = contests(:four)
    @submission = submissions(:team_submission_one)
    @submission.generate_subtask_result
    @submission.save!
    sign_in users(:adminOne)
  end

  teardown do
    Rails.configuration.x.settings = @previous
    Rails.application.reload_routes!
  end

  test "contest submission page links old results under the contest" do
    get contest_submission_url(@contest, @submission)
    assert_response :success
    assert_select "a[href=?]", "/contests/#{@contest.id}/submissions/#{@submission.id}/old", text: "View Old Results"
  end

  test "old results of a contest submission are reachable" do
    get "/submissions/#{@submission.id}/old"
    assert_redirected_to "/contests/#{@contest.id}/submissions/#{@submission.id}/old"
    follow_redirect!
    assert_response :success
    assert_select "a[href=?]", "/contests/#{@contest.id}/submissions/#{@submission.id}", text: "View New Results"
  end

  test "old results of a contest submission use the contest layout" do
    get "/contests/#{@contest.id}/submissions/#{@submission.id}/old"
    assert_response :success
    assert_select "a[href=?]", contest_posts_path(@contest), text: "Q & A"
  end
end

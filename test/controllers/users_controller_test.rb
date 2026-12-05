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

  {
    "array" => ["", "WA"],
    "hash" => { "0" => "", "1" => "WA" },
    "scalar" => "WA",
  }.each do |parameter_shape, values|
    test "failed rejudges filter by current verdict with #{parameter_shape} parameters" do
      get changed_submissions_user_path(@user), params: { filter_status: values }

      assert_response :success
      assert_select '#filter_status option[selected]', count: 1
      assert_select '#filter_status option[selected][value="WA"]', count: 1
      assert_select 'table tbody tr', count: 1
      assert_select "table a[href='#{submission_path(@wa_submission)}']", count: 1
      assert_select "table a[href='#{submission_path(@tle_submission)}']", count: 0
    end
  end

  test "failed rejudges without a verdict filter include all changed verdicts" do
    get changed_submissions_user_path(@user)

    assert_response :success
    assert_select '#filter_status option[selected]', count: 0
    assert_select "table a[href='#{submission_path(@wa_submission)}']", count: 1
    assert_select "table a[href='#{submission_path(@tle_submission)}']", count: 1
  end
end

require "test_helper"

class ErrorsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @previous = Rails.application.env_config["action_dispatch.show_detailed_exceptions"]
    Rails.application.env_config["action_dispatch.show_detailed_exceptions"] = false
  end

  teardown do
    Rails.application.env_config["action_dispatch.show_detailed_exceptions"] = @previous
  end

  test "does not store error pages as the previous location" do
    get "/no_such_page"
    assert_nil session[:previous_url]
  end

  test "malformed requests show the error page" do
    contest, registration = contests(:four), contest_registrations(:one)
    get "/submissions?filter_username=%FF"
    assert_error_page :bad_request
    post "/users/sign_in", params: "user=%FF"
    assert_error_page :bad_request
    post sign_in_post_single_contest_url(contest)
    assert_error_page :bad_request

    sign_in users(:adminOne)
    patch contest_contest_registration_url(contest, registration), params: { contest_registration: { approved: "" } }
    assert_error_page :bad_request
    [nil, "/contests/#{contest.id}", "/single_contest/#{contest.id}"].each do |scope|
      switch_user(users(:userOne), single_contest: (contest if scope.to_s.start_with?("/single")))
      get "#{scope}/submissions/new"
      assert_error_page :bad_request
    end
  end

  test "values that do not fit the database show the error page" do
    sign_in users(:adminOne)
    get root_url
    { contest: [{ show_detail_result: "" }, { cd_time: 10**12 }, { title: "x" * 256 }], problem: [{ subtasks_attributes: [{ score: 10**15 }] }] }.each do |name, values|
      values.each do |attributes|
        patch "/#{name}s/#{{ contest: contests(:one), problem: problems(:one) }[name].id}", params: { name => attributes }
        assert_error_page :unprocessable_content
      end
    end
  end

  private

  def assert_error_page(status, text = Rack::Utils::HTTP_STATUS_CODES[Rack::Utils.status_code(status)])
    assert_response status
    assert_equal "text/html", response.media_type
    assert_select ".alert-danger", /Oh No! #{text}\z/
  end
end

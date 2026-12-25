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
end

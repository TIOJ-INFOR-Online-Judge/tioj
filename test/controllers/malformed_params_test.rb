require "test_helper"

class MalformedParamsTest < ActionDispatch::IntegrationTest
  test "missing and malformed forms are bad requests" do
    sign_in users(:adminOne)
    get root_url # keeps the session when a request fails
    submission = submissions(:ac)
    [announcements(:one), contests(:four), posts(:two), problems(:one), submission, teams(:one)].each do |record|
      root = record.model_name.param_key
      [{}, { root => "x" }, { root => ["x"] }].each { |params| assert_bad_request record, params }
    end
    assert_bad_request submission, submission: { compiler_id: submission.compiler_id, code_content_attributes: { code: ["x"] } }
  end

  private

  def assert_bad_request(record, params)
    patch polymorphic_path(record), params: params
    assert_equal [400, "text/html"], [response.status, response.media_type], "#{record.class} #{params}"
  end
end

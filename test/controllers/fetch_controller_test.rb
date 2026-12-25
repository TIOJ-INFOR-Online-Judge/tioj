require "test_helper"

class FetchControllerTest < ActionDispatch::IntegrationTest
  test "testdata requires the exact judge key" do
    JudgeServer.new(name: "Blank key", key: "").save!(validate: false)
    JudgeServer.new(name: "Null key").save!(validate: false)
    judge = JudgeServer.create!(name: "Valid", key: "fetch-controller-test-key")

    ["", "?key", "?key=", "?key=%20", "?key[]=", "?key[]", "?key[]=#{judge.key}", "?key[a]=#{judge.key}", "?key=other"].each do |query|
      get "/fetch/testdata#{query}", params: {}
      assert_response :unauthorized, query
    end

    get "/fetch/testdata", params: {key: judge.key, tid: 0}
    assert_response :not_found
  end
end

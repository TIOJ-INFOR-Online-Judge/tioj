require "test_helper"

class JudgeServersControllerTest < ActionDispatch::IntegrationTest
  test "create ignores mass-assigned id" do
    sign_in users(:adminOne)
    id = 987654
    post judge_servers_url, params: { judge_server: { id: id, name: "js", key: "k", ip: "1.2.3.4" } }
    assert_nil JudgeServer.find_by(id: id)
  end
end

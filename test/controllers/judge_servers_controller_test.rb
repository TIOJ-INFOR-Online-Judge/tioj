require "test_helper"

class JudgeServersControllerTest < ActionDispatch::IntegrationTest
  test "create ignores mass-assigned id" do
    sign_in users(:adminOne)
    id = 987654
    assert_difference("JudgeServer.count") do
      post judge_servers_url, params: { judge_server: { id: id, name: "js", key: "k", ip: "1.2.3.4" } }
    end
    assert_redirected_to judge_server_url(JudgeServer.last)
    assert_nil JudgeServer.find_by(id: id)
  end
end

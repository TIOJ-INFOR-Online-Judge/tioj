require "test_helper"

class AdminJudgeServersTest < ActionDispatch::IntegrationTest
  test "site admins have no judge server pages" do
    sign_in users(:adminOne)
    get "/judge_servers"
    assert_response :not_found
  end

  test "new judge servers get a random key" do
    sign_in admin_users(:admin), scope: :admin_user
    keys = Array.new(2) do
      get new_admin_judge_server_url
      css_select("#judge_server_key").first["value"]
    end
    assert keys.all?(&:present?)
    assert_equal 2, keys.uniq.size

    post admin_judge_servers_url, params: { judge_server: { name: "js", key: keys[0] } }
    get edit_admin_judge_server_url(JudgeServer.find_by!(key: keys[0]))
    assert_select "#judge_server_key[value='#{keys[0]}']", 1
  end
end

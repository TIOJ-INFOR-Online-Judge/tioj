require "test_helper"

class TeamsControllerTest < ActionDispatch::IntegrationTest
  include TemporaryAvatars

  setup do
    @user_one = users(:userOne)
    @team_one = teams(:one)
  end

  test "should get index" do
    sign_in @user_one
    get teams_url
    assert_response :success
  end

  test "should show team" do
    sign_in @user_one
    get team_url(@team_one)
    assert_response :success
  end

  test "team member table keeps every member row in one body" do
    sign_in @user_one
    get team_url(@team_one)
    assert_response :success

    # Parse like a browser does: a stray </tbody> splits later rows into implicit bodies.
    document = Nokogiri::HTML5(response.body)
    table = document.xpath("//table[.//th[normalize-space()='Username']]").first
    assert table, "team member table should be rendered"

    member_rows = table.css("tr").select { |row| row.at_css("td") }
    assert_equal @team_one.users.count, member_rows.size
    assert_equal 1, table.css("tbody").size
    assert_equal 1, member_rows.map(&:parent).uniq.size
  end

  test "should get new" do
    sign_in @user_one
    get new_team_url
    assert_response :success
  end

  test "should create team" do
    sign_in @user_one
    assert_difference("Team.count") do
      post teams_url, params: { team: { name: "New_Team_123", school: "New School" } }
    end
    assert_redirected_to team_url(Team.last)
  end

  def new_team_with(*users)
    Team.create!(name: "Tmp_Team_#{SecureRandom.hex(3)}", school: "S").tap do |t|
      users.each { |u| TeamUserJoint.create!(team: t, user: u) }
    end
  end

  test "destroy team removes its joints" do
    team = new_team_with(@user_one)
    sign_in @user_one
    delete team_url(team)
    assert_not TeamUserJoint.exists?(team_id: team.id)
  end

  test "destroy team with registrations is refused" do
    sign_in @user_one
    assert_no_difference("Team.count") { delete team_url(@team_one) }
    assert_redirected_to team_url(@team_one)
    assert flash[:alert].present?
  end

  test "remove user not in team returns 404" do
    sign_in @user_one
    delete remove_user_team_url(@team_one, user_id: users(:adminOne).id)
    assert_response :not_found
  end

  test "remove user keeps their contest registrations" do
    sign_in @user_one
    reg = contest_registrations(:two)
    delete remove_user_team_url(@team_one, user_id: users(:userTwo).id)
    assert_equal @team_one.id, reg.reload.team_id
    assert_equal 1, @team_one.team_user_joints.count
  end

  test "team without a token cannot be joined" do
    team = new_team_with(@user_one)
    sign_in users(:userTwo)
    [nil, ""].each do |token|
      team.update_column(:token, token)
      [{}, {token: ""}].each do |params|
        assert_no_difference("TeamUserJoint.count") { post invite_team_url(team), params: params }
        assert_equal "Invalid token", flash[:alert]
      end
    end
  end

  def listed_teams(**params)
    get teams_url, params: params
    assert_response :success
    css_select("tbody tr td:first-child a").map { |link| link[:href][/\d+\z/].to_i }
  end

  test "malformed team search values do not raise" do
    [["Team"], { a: "Team" }].each { |value| assert_equal [], listed_teams(search_teamname: value) }
    [["userOne"], { a: "userOne" }, [{ a: "userOne" }]].each do |value|
      get teams_url, params: { search_username: value }
      assert_denied teams_path, "No such user."
    end
  end
end

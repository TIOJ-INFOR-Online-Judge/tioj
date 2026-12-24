require "test_helper"

class ContestsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @contest_one = contests(:one)
    @contest_two = contests(:two)
    @contest_three = contests(:three)
    @user_one = users(:userOne)
    @user_two = users(:userTwo)
    @team_one = teams(:one)
    @admin_one = users(:adminOne)
  end

  test "should get index" do
    get contests_url
    assert_response :success
  end

  test "should show contest" do
    get contest_url(@contest_one)
    assert_response :success
  end

  test "should get new" do
    sign_in @admin_one
    get new_contest_url
    assert_response :success
  end

  test "should register as individual" do
    sign_in @user_one
    post register_update_contest_url(@contest_two)
    assert_response :redirect
    assert_not_nil @contest_two.find_registration(@user_one)
  end

  test "should register as team" do
    sign_in @user_one
    post register_update_contest_url(@contest_three), params: { team_id: @team_one.id }
    assert_response :redirect
    registration = @contest_three.find_registration(@user_one)
    assert_not_nil registration
    assert_equal @team_one, registration.team
  end

  test "should not register as team if not allowed" do
    sign_in @user_one
    post register_update_contest_url(@contest_two), params: { team_id: @team_one.id }
    assert_response :redirect
    assert_nil @contest_two.find_registration(@user_one)
  end

  test "should unregister" do
    sign_in @user_one
    post register_update_contest_url(@contest_two)
    assert_not_nil @contest_two.find_registration(@user_one)
    post register_update_contest_url(@contest_two), params: { cancel: '1' }
    assert_response :redirect
    assert_nil @contest_two.find_registration(@user_one)
  end

  test "should get dashboard" do
    sign_in @admin_one
    get dashboard_contest_url(@contest_one)
    assert_response :success

    sign_in @user_one
    get dashboard_contest_url(@contest_one)
    assert_response :success
  end

  test "should not mass assign contest id" do
    sign_in @admin_one
    id = Contest.maximum(:id) + 1000
    assert_difference("Contest.count") do
      post contests_url, params: { contest: { id: id, title: "t", start_time: 1.day.from_now, end_time: 2.days.from_now,
                                             register_before: 1.day.from_now, contest_type: "ioi", register_mode: "no_register" } }
    end
    assert_redirected_to contest_url(Contest.last)
    assert_nil Contest.find_by(id: id)
  end

  test "update without compiler_ids keeps banned compilers" do
    sign_in @admin_one
    BanCompiler.create!(compiler: compilers(:c99), with_compiler: @contest_one)
    patch contest_url(@contest_one), params: { contest: { title: "new" } }
    assert_equal 1, @contest_one.reload.ban_compilers.count
  end

  test "update with all banned compilers unchecked clears them" do
    sign_in @admin_one
    BanCompiler.create!(compiler: compilers(:c99), with_compiler: @contest_one)
    patch contest_url(@contest_one), params: { contest: { compiler_ids: [""] } }
    assert_redirected_to contest_url(@contest_one)
    assert_empty @contest_one.reload.ban_compilers
  end

  test "set_contest_task with invalid alter_to does not raise" do
    sign_in @admin_one
    post set_contest_task_contest_url(contests(:four)), params: { alter_to: 99 }
    assert_redirected_to contest_url(contests(:four))
    assert flash[:alert].present?
  end

  test "unregister with mismatched team alerts" do
    sign_in @user_one
    post register_update_contest_url(contests(:four)), params: { cancel: '1' }
    assert flash[:alert].present?
    assert_not_nil contests(:four).find_registration(@user_one)
  end

  test "removed team member can unregister" do
    TeamUserJoint.where(team: @team_one, user: @user_two).delete_all
    sign_in @user_two
    post register_update_contest_url(contests(:four)), params: { cancel: '1', team_id: @team_one.id }
    assert flash[:notice].present?
    assert_nil contests(:four).find_registration(@user_two)
  end

  test "dashboard ignores unapproved team registrations" do
    ContestRegistration.create!(user: users(:userThree), contest: contests(:four), team: teams(:two), approved: false)
    get dashboard_contest_url(contests(:four))
    assert_response :success
    assert_no_match "Team Two", response.body
  end

  test "dashboard_update requires contest started" do
    sign_in @user_one
    get dashboard_update_contest_url(@contest_two), xhr: true
    assert_redirected_to contest_url(@contest_two)
    assert_equal 'Contest has not yet started.', flash[:notice]
  end

  test "single contest sign out without session" do
    delete sign_out_single_contest_url(@contest_one)
    assert_redirected_to single_contest_url(@contest_one)
  end

  test "register page labels the team select before registration" do
    sign_in @user_one
    get register_contest_url(@contest_three)
    assert_response :success
    assert_select "label[for='team_id']", text: "Register as team"
    assert_select "select#team_id[name='team_id']", count: 1
    assert_select "#team_id", count: 1
  end

  test "register page keeps a unique team_id DOM ID and label when registered as a team" do
    sign_in @user_one
    get register_contest_url(contests(:four))
    assert_response :success
    assert_select "label[for='team_id']", text: "As team"
    assert_select "#team_id", count: 1
    assert_select "select#team_id[disabled]", count: 1
    assert_select "input[type='hidden'][name='team_id'][value='#{@team_one.id}']", count: 1
    assert_select "input[type='hidden'][name='team_id'][id]", count: 0
  end
end

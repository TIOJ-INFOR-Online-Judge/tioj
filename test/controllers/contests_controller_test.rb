require "test_helper"

class ContestsControllerTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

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

  test "new contest page with a query string is not a contest" do
    sign_in @admin_one
    get new_contest_url(x: 1)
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

  test "should update whether questions are allowed before the contest starts" do
    sign_in @admin_one
    get edit_contest_url(@contest_one)
    assert_select "input[type=checkbox][name='contest[allow_qa_before_start]'][checked]", 1
    patch contest_url(@contest_one), params: { contest: { allow_qa_before_start: "0" } }
    assert_not @contest_one.reload.allow_qa_before_start
  end

  test "set_contest_task accepts only an enum number" do
    sign_in @admin_one
    contest = contests(:four)
    states = -> { contest.problems.reload.map(&:visible_state) }
    [{}, { alter_to: "" }, { alter_to: "bogus" }, { alter_to: "1x" }, { alter_to: ["0"] }, { alter_to: { a: "0" } }].each do |params|
      assert_no_changes states, params.inspect do
        post set_contest_task_contest_url(contest), params: params
      end
      assert_redirected_to contest_url(contest)
      assert_equal "Invalid visibility state.", flash[:alert]
    end
    { "2" => "invisible", "1" => "contest" }.each do |value, state|
      post set_contest_task_contest_url(contest), params: { alter_to: value }
      assert_equal [state], states.call.uniq
    end
  end

  test "failed update keeps tasks and banned compilers" do
    sign_in @admin_one
    contest = contests(:four)
    id = compilers(:c99).id
    joints = contest.contest_problem_joints.each_with_index.to_h { |x, i| [i.to_s, { id: x.id, problem_id: x.problem_id }] }
    assert_no_changes -> { [contest.contest_problem_joints.reload.ids, contest.ban_compilers.reload.ids] } do
      patch contest_url(contest), params: { contest: { compiler_ids: [id, id], freeze_minutes: -1, contest_problem_joints_attributes: joints } }
    end
    assert_response :success
    assert_match "Freeze minutes must be greater than or equal to 0", response.body
  end

  test "invalid enum values are form errors" do
    sign_in @admin_one
    fields = %w[contest_type register_mode]
    assert_no_changes -> { @contest_one.reload.attributes } do
      patch contest_url(@contest_one), params: { contest: fields.index_with("bogus") }
    end
    assert_response :success
    fields.each { |field| assert_select ".alert-danger li", "#{field.humanize} is not included in the list" }
  end

  test "contest pages without titles" do
    sign_in users(:adminOne)
    contest = contests(:four)
    contest.update_column(:title, nil)
    contest.problems.first.update_column(:name, nil)
    [edit_contest_url(contest), dashboard_contest_url(contest), contest_url(contest)].each do |url|
      get url
      assert_response :success
    end
  end

  test "register page offers teams only when the contest allows them" do
    sign_in users(:userOne)
    { two: 0, three: 1 }.each do |name, count|
      get register_contest_url(contests(name))
      assert_response :success
      assert_select "select#team_id", count
      assert_select ".alert", text: /team registration/, count: count
      assert_select "input[type=submit][value=Register]", count + 1
    end
  end

  test "own score notice is shown only on the dashboard" do
    contest = contests(:four)
    contest.update!(dashboard_during_contest: false, freeze_minutes: 10000)
    sign_in users(:userOne)
    notice = "You can only see your own score."

    get dashboard_contest_url(contest)
    assert_match notice, response.body
    get contests_url
    assert_no_match notice, response.body

    get dashboard_update_contest_url(contest), xhr: true
    assert_response :success
    get contests_url
    assert_no_match notice, response.body
  end

  test "new IOI dashboard works without subtask results" do
    contest = contests(:four)
    contest.update!(contest_type: :ioi_new)
    get dashboard_contest_url(contest)
    assert_response :success
  end

  test "set_contest_task changes nothing if a problem is invalid" do
    contest, invalid = contests(:four), problems(:contest_only)
    invalid.update_column(:num_stages, 0)
    sign_in @admin_one
    assert_no_changes -> { contest.problems.reload.map(&:visible_state) } do
      post set_contest_task_contest_url(contest), params: { alter_to: "2" }
    end
    assert_denied contest_path(contest), "Problem #{invalid.id} cannot be updated: Num stages must be in 1..10."
    assert_nil flash[:notice]
  end

  test "registering twice at the same time is a form error" do
    contest = contests(:four)
    sign_in @user_one
    ContestRegistration.define_method(:valid?) { |*| true }
    assert_no_difference("ContestRegistration.count") { post register_update_contest_url(contest) }
    assert_form_errors "User has already been taken"
  ensure
    ContestRegistration.remove_method(:valid?)
  end

  # joints a, b and c have the problems p, q and r; nil is a new joint
  TASK_CHANGES = {
    "swaps two" => [[{ id: :a, problem_id: :q }, { id: :b, problem_id: :p }], [%i[a q], %i[b p], %i[c r]]],
    "rotates all" => [[{ id: :a, problem_id: :q }, { id: :b, problem_id: :r }, { id: :c, problem_id: :p }], [%i[a q], %i[b r], %i[c p]]],
    "passes a problem to another row" => [[{ id: :b, problem_id: :p }, { id: :a, problem_id: :s }], [%i[a s], %i[b p], %i[c r]]],
    "passes a problem to a new row" => [[{ problem_id: :p }, { id: :a, problem_id: :s }], [%i[a s], %i[b q], %i[c r], [nil, :p]]],
    "removes one and adds it again" => [[{ id: :a, problem_id: :p, _destroy: true }, { problem_id: :p }], [%i[b q], %i[c r], [nil, :p]]],
    "adds one and removes its old row afterwards" => [[{ problem_id: :p }, { id: :a, _destroy: "1" }], [%i[b q], %i[c r], [nil, :p]]],
    "removes one and passes its problem on" => [[{ id: :c, problem_id: :p }, { id: :a, _destroy: true }], [%i[b q], %i[c p]]],
    "removes one whose problem does not exist" => [[{ id: :a, problem_id: 0, _destroy: true }], [%i[b q], %i[c r]]],
    "removes all" => [%i[a b c].map { |id| { id:, _destroy: true } }, []],
    "ignores rows without changes" => [[{ id: :a }, { id: :b, _destroy: false }, { problem_id: "", _destroy: "1" }, { problem_id: :p, _destroy: true }], [%i[a p], %i[b q], %i[c r]]],
    "refuses an unlisted task" => [[{ problem_id: :p }], :refused],
    "refuses an unlisted task in an existing row" => [[{ id: :a, problem_id: :q }], :refused],
    "refuses a listed task" => [[{ id: :a, problem_id: :p }, { problem_id: :p }], :refused],
    "refuses a swapped task" => [[{ id: :a, problem_id: :q }, { id: :b, problem_id: :p }, { problem_id: :q }], :refused],
    "refuses a removed task twice" => [[{ id: :a, _destroy: true }, { problem_id: :p }, { problem_id: :p }], :refused],
  }

  TASK_CHANGES.each do |name, (rows, expected)|
    test "changing the tasks #{name}" do
      contest = contests(:four)
      contest.contest_problem_joints.delete_all
      problems = { p: problems(:one), q: problems(:contest_only), r: problems(:invisible), s: problems(:one).dup.tap(&:save!) }.transform_values(&:id)
      joints = { a: :p, b: :q, c: :r }.transform_values { |problem| contest.contest_problem_joints.create!(problem_id: problems[problem]).id }
      tasks = -> { ContestProblemJoint.where(contest:).pluck(:id, :problem_id).map { |id, problem_id| [joints.key(id), problems.key(problem_id)] } }
      rows = rows.map { |row| row.merge({ id: joints[row[:id]], problem_id: problems.fetch(row[:problem_id], row[:problem_id]) }.slice(*row.keys)) }
      before = tasks.call
      sign_in @admin_one
      assert_broadcasts("ranklist_update_#{contest.id}", expected == :refused ? 0 : 1) do
        patch contest_url(contest), params: { contest: { title: "New", contest_problem_joints_attributes: rows.each_with_index.to_h { |row, i| [i.to_s, row] } } }
      end
      if expected == :refused
        assert_form_errors "Problems contain duplicates"
        assert_equal ["contestFour", before], [contest.reload.title, tasks.call]
      else
        assert_redirected_to contest_path(contest)
        assert_equal ["New", expected], [contest.reload.title, tasks.call]
      end
    end
  end

  test "duplicate compilers are collapsed" do
    sign_in @admin_one
    id = compilers(:c99).id
    patch contest_url(@contest_one), params: { contest: { compiler_ids: [id, id] } }
    assert_redirected_to contest_path(@contest_one)
    assert_equal [id], @contest_one.ban_compilers.reload.pluck(:compiler_id)
  end

  %i[start_time end_time register_before].product(["0000-01-01", "10000-01-02"]).each do |field, date|
    test "#{field} #{date} is a form error" do
      sign_in @admin_one
      assert_no_changes -> { @contest_one.reload.attributes } do
        patch contest_url(@contest_one), params: { contest: { field => date } }
      end
      assert_response :success
      assert_select ".alert-danger li", "#{field.to_s.humanize} is out of range"
    end
  end
end

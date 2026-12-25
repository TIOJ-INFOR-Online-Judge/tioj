require "test_helper"

class ProblemsControllerTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @problem = problems(:one)
    @problem_invisible = problems(:invisible)
  end

  test "should get index" do
    get problems_url
    assert_response :success
  end

  test "should get problem" do
    get problem_url(@problem)
    assert_response :success
  end

  test "problem visibility should be correct" do
    get problem_url(@problem_invisible)
    assert_response :missing

    sign_in users(:userOne)
    get problem_url(@problem_invisible)
    assert_response :missing
    sign_out :user

    sign_in users(:adminOne)
    get problem_url(@problem_invisible)
    assert_response :success
  end

  test "should get ranklist" do
    get ranklist_problem_url(@problem)
    assert_response :success
  end

  test "should create problem" do
    sign_in users(:adminOne)
    assert_difference("Problem.count") do
      post problems_url, params: {problem: @problem.attributes.except('id')}
    end
    assert_response :redirect
    assert_match /\/problems\/[0-9]+/, @response.redirect_url
  end

  test "should get edit" do
    sign_in users(:adminOne)
    get edit_problem_url(@problem)
    assert_response :success
  end

  test "should update problem" do
    sign_in users(:adminOne)
    patch problem_url(@problem), params: { problem: { name: @problem.name } }
    assert_response :redirect
    assert_match /\/problems\/[0-9]+/, @response.redirect_url
  end

  test "should update whether a special judge crash counts as WA" do
    sign_in users(:adminOne)
    assert_not @problem.judge_re_as_wa

    patch problem_url(@problem), params: { problem: { judge_re_as_wa: "1" } }
    assert_redirected_to problem_url(@problem)
    assert @problem.reload.judge_re_as_wa

    patch problem_url(@problem), params: { problem: { judge_re_as_wa: "0" } }
    assert_redirected_to problem_url(@problem)
    assert_not @problem.reload.judge_re_as_wa
  end

  test "should not destroy problem" do
    sign_in users(:adminOne)
    assert_difference("Problem.count", 0) do
      delete problem_url(@problem)
    end
    assert_response :redirect
  end

  test "normal user should not edit problems" do
    sign_in users(:userOne)

    post problems_url, params: {problem: @problem.attributes.except('id')}
    assert_no_permission
    patch problem_url(@problem), params: { problem: { name: @problem.name } }
    assert_no_permission
  end

  test "normal user should not rejudge problem" do
    sign_in users(:userOne)

    post rejudge_problem_url(@problem)
    assert_no_permission
  end

  test "help collapse toggles announce their collapsed state" do
    sign_in users(:adminOne)
    get new_problem_url
    assert_response :success

    %w[stagesDescription problemProgDescription scoringArgsDescription summaryDescription].each do |target|
      assert_select "a[role=button][href='##{target}'][aria-expanded=false]", 1
    end
  end

  test "normal user should not delete submissions" do
    sign_in users(:userOne)

    post delsub_problem_url(@problem)
    assert_no_permission
  end

  test "update ignores page param" do
    sign_in users(:adminOne)
    patch problem_url(@problem), params: {problem: {page: 1}}
    assert_redirected_to problem_url(@problem)
  end

  test "create ignores id param" do
    sign_in users(:adminOne)
    assert_difference("Problem.count") do
      post problems_url, params: {problem: @problem.attributes.except('id').merge(id: 987654)}
    end
    assert_redirected_to problem_url(Problem.last)
    assert_nil Problem.find_by(id: 987654)
  end

  test "update without compiler_ids keeps banned compilers" do
    sign_in users(:adminOne)
    assert_no_difference("@problem_invisible.compilers.count") do
      patch problem_url(@problem_invisible), params: {problem: {name: "New"}}
    end
  end

  test "update with all banned compilers unchecked clears them" do
    sign_in users(:adminOne)
    patch problem_url(@problem_invisible), params: {problem: {compiler_ids: [""]}}
    assert_redirected_to problem_url(@problem_invisible)
    assert_empty @problem_invisible.reload.compilers
  end

  test "rejudge broadcasts problem id" do
    sign_in users(:adminOne)
    assert_broadcast_on('fetch', {type: 'notify', action: 'problem_rejudge', problem_id: @problem.id}) do
      post rejudge_problem_url(@problem)
    end
  end

  test "problem lists do not reveal hidden problems" do
    hidden = insert_hidden_problems(100)
    visible = @problem.dup
    visible.update!(name: "ProblemLast", tag_list: "graph")
    @problem.update!(visible_state: :contest)
    @problem_invisible.update!(tag_list: "graph")
    tagging = visible.taggings.sole.attributes.except("id")
    ActsAsTaggableOn::Tagging.insert_all!(hidden.map { |id| tagging.merge("taggable_id" => id) })

    [problems_url, problems_tag_url("graph"), problems_tag_url("graph", search_name: "Problem")].each do |url|
      sign_out :user
      get url
      assert_equal [visible.id.to_s], css_select("tbody tr td:nth-child(2)").map(&:text)
      assert_select ".pagination", 0
      assert_select "#search_id[min='#{visible.id}'][max='#{visible.id}']", 1

      sign_in users(:adminOne)
      get url
      assert_select "tbody tr", 100
      assert_select ".pagination"
      assert_select "#search_id[min='#{Problem.minimum(:id)}'][max='#{Problem.maximum(:id)}']", 1
    end
  end
end

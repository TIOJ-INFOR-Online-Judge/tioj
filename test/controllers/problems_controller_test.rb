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
    patch problem_url(@problem), params: {problem: {name: "Renamed", page: 1}}
    assert_redirected_to problem_url(@problem)
    assert_equal "Renamed", @problem.reload.name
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

  test "malformed search values do not raise" do
    [["One"], { a: "One" }].each do |value|
      get problems_url, params: { search_name: value, tag: value }
      assert_response :success
      get problems_url, params: { search_id: value }
      assert_response :redirect
    end
  end

  test "failed update keeps banned compilers but shows the selection" do
    sign_in users(:adminOne)
    id = compilers(:c99).id
    { @problem => [["", id], 1], @problem_invisible => [[""], 0] }.each do |problem, (ids, checked)|
      assert_no_changes -> { problem.ban_compilers.reload.ids } do
        patch problem_url(problem), params: {problem: {compiler_ids: ids, score_precision: 99}}
      end
      assert_response :success
      assert_select "input[type=checkbox][name='problem[compiler_ids][]'][checked]", checked
    end
  end

  test "invalid enum values are form errors" do
    sign_in users(:adminOne)
    fields = %w[visible_state specjudge_type interlib_type summary_type discussion_visibility]
    assert_no_changes -> { [@problem.reload.attributes, SampleTestdatum.count] } do
      patch problem_url(@problem), params: {problem: {**fields.index_with("bogus"), sample_testdata_attributes: [{input: "1", output: "1", display_type: "bogus"}]}}
    end
    assert_response :success
    [*fields, "sample_testdata_display_type"].each { |field| assert_select ".alert-danger li", "#{field.humanize} is not included in the list" }
  end

  test "create without verdict_ignore_td_list" do
    sign_in users(:adminOne)
    assert_difference("Problem.count") do
      post problems_url, params: {problem: {name: "P", specjudge_type: "none", interlib_type: "none", summary_type: "none"}}
    end
    assert_equal "", Problem.last.verdict_ignore_td_list
  end

  test "changing subtask lists recalculates scores" do
    sign_in users(:adminOne)
    submission = submissions(:ac)
    submission.submission_testdata_results.find_by(position: 1).update!(score: 0)
    submission.generate_subtask_result
    submission.save!
    subtask = subtasks(:one_1)
    { "1,1-9" => ["1", 0], "5,0" => ["0", 50] }.each do |list, (saved, score)|
      patch problem_url(@problem), params: {problem: {subtasks_attributes: [{id: subtask.id, td_list: list}]}}
      assert_redirected_to problem_url(@problem)
      assert_equal saved, subtask.reload.td_list
      assert_equal score, submission.reload.score
    end
    assert_difference("@problem.subtasks.count") do
      patch problem_url(@problem), params: {problem: {subtasks_attributes: [{constraints: "text", score: 0}]}}, as: :json
    end
    assert_equal "", @problem.subtasks.order(:id).last.td_list
  end

  test "problem with the same tag and solution tag is listed once" do
    @problem.update!(tag_list: "graph", solution_tag_list: "graph")
    get problems_tag_url("graph")
    assert_equal [@problem.id.to_s], css_select("tbody tr td:nth-child(2)").map(&:text)
  end

  test "problem pages without a name" do
    sign_in users(:adminOne)
    problem = problems(:one)
    problem.update_column(:name, nil)
    [edit_problem_url(problem), problem_url(problem), ranklist_problem_url(problem)].each do |url|
      get url
      assert_response :success
    end
  end

  test "unknown compilers, samples and subtasks redirect back" do
    sign_in users(:adminOne)
    foreign = @problem_invisible.subtasks.create!(score: 1)
    [edit_problem_url(@problem), edit_contest_problem_url(contests(:four), @problem)].each do |page|
      [{ compiler_ids: ["0"] }, { subtasks_attributes: { "0" => { id: foreign.id, score: 5 } } }, { sample_testdata_attributes: { "0" => { id: 0, input: "1" } } }].each do |attributes|
        assert_no_changes -> { [@problem.reload.attributes, foreign.reload.attributes] } do
          patch page.delete_suffix("/edit"), params: { problem: { name: "New", **attributes } }, headers: { "Referer" => page }
        end
        assert_denied page, "Invalid compiler, sample testdatum or subtask."
      end
    end
  end

  test "deleting submissions of an unknown problem is not found" do
    sign_in users(:adminOne)
    assert_no_difference("Submission.count") { post delsub_problem_url(0) }
    assert_response :not_found
  end

  {
    "a blank subtask score" => [{ subtasks_attributes: [{ constraints: "text", score: "" }] }, "Subtasks score is not a number"],
    "an unknown special judge compiler" => [{ specjudge_compiler_id: 0 }, "Specjudge compiler can't be blank"],
    "an unknown summary compiler" => [{ summary_compiler_id: 0 }, "Summary compiler can't be blank"],
    "an unknown problem program compiler" => [{ problem_prog_compiler_id: 0 }, "Problem prog compiler can't be blank"],
  }.each do |name, (attributes, message)|
    test "#{name} is a form error" do
      sign_in users(:adminOne)
      assert_no_changes -> { [@problem.reload.attributes, @problem.subtasks.count] } do
        patch problem_url(@problem), params: { problem: { name: "New", **attributes } }
      end
      assert_response :success
      assert_select ".alert-danger li", message
    end
  end

  test "update without a special judge type does not assign a special judge compiler" do
    sign_in users(:adminOne)
    assert_nil @problem.specjudge_compiler_id
    patch problem_url(@problem), params: { problem: { name: "New" } }
    assert_redirected_to problem_url(@problem)
    assert_nil @problem.reload.specjudge_compiler_id
  end
end

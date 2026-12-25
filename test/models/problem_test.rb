require "test_helper"

class ProblemTest < ActiveSupport::TestCase
  test "testdata lists are sorted, merged and clipped on save" do
    problem = problems(:one)
    problem.update!(verdict_ignore_td_list: "7,1,0")
    assert_equal "0-1", problem.reload.verdict_ignore_td_list
    problem.update!(verdict_ignore_td_list: nil)
    assert_equal "", problem.reload.verdict_ignore_td_list

    { "1,0,0-5" => "0-1", "3-4" => "", nil => "" }.each do |list, saved|
      assert_equal saved, problem.subtasks.create!(td_list: list, score: 0).reload.td_list
    end

    created = Problem.create!(problem.attributes.except("id").merge(verdict_ignore_td_list: nil, subtasks_attributes: [{td_list: "0-4", score: 100}]))
    assert_equal ["", [""]], [created.reload.verdict_ignore_td_list, created.subtasks.map(&:td_list)]
  end

  test "testdata lists are kept while testdata is being replaced" do
    problem = problems(:one)
    problem.update!(verdict_ignore_td_list: "1,0")
    problem.testdata.delete_all
    problem.update!(visible_state: :contest, subtasks_attributes: [{id: subtasks(:one_2).id, constraints: "changed"}])
    assert_equal ["0-1", "1"], [problem.reload.verdict_ignore_td_list, subtasks(:one_2).reload.td_list]
  end

  test "stage list follows the number of stages" do
    problem = problems(:one)
    problem.update!(num_stages: 3, problem_prog_stage_list: "2,1,7", problem_prog_compiler: compilers(:c99))
    assert_equal "1-2", problem.reload.problem_prog_stage_list
    problem.update!(num_stages: 2)
    assert_equal "1", problem.reload.problem_prog_stage_list
    problem.update!(num_stages: 1, problem_prog_compiler: nil)
    assert_equal "", problem.reload.problem_prog_stage_list
    problem.update!(problem_prog_stage_list: nil)
    assert_equal "", problem.reload.problem_prog_stage_list
  end
end

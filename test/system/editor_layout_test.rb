require "application_system_test_case"

class EditorLayoutTest < ApplicationSystemTestCase
  setup do
    sign_in users(:adminOne)
  end

  test "an added contest task shares the existing tasks' container" do
    contest = contests(:four)
    visit edit_contest_path(contest)

    assert_added_row_shares_parent("input[id^='contest_contest_problem_joints_attributes_'][id$='_problem_id']",
      add_link: "Add a task", existing_count: contest.contest_problem_joints.count)
  end

  test "an added subtask shares the existing subtasks' container" do
    problem = problems(:one)
    visit edit_problem_path(problem)
    click_link "Judge Settings"

    assert_added_row_shares_parent("input[id^='problem_subtasks_attributes_'][id$='_td_list']",
      add_link: "Add a subtask", existing_count: problem.subtasks.count)
  end

  private

  def assert_added_row_shares_parent(field_selector, add_link:, existing_count:)
    assert_selector field_selector, count: existing_count
    click_link add_link
    assert_selector field_selector, count: existing_count + 1

    assert page.evaluate_script(<<~JS, field_selector), "new and existing nested rows should be siblings"
      ((fields) => {
        const [first, ...rest] = Array.from(fields, field => field.closest(".fields"));
        return first && rest.every(row => row && row.parentElement === first.parentElement);
      })(document.querySelectorAll(arguments[0]))
    JS
  end
end

require "application_system_test_case"

class ProblemFormTest < ApplicationSystemTestCase
  # The visible text entry of the tag widget (jquery.tagsinput or Tom Select).
  TAG_ENTRY = "#problem_tag_list_tag, #problem_tag_list-ts-control"

  setup do
    @problem = problems(:one)
    sign_in users(:adminOne)
  end

  test "a typed tag is kept when the form is submitted without confirming it" do
    visit edit_problem_path(@problem)

    find(TAG_ENTRY).send_keys("pending-tag")
    click_button "Update Problem"

    assert_text "Problem was successfully updated."
    assert_includes @problem.reload.tag_list, "pending-tag"
  end

  test "re-entering an existing tag does not duplicate it" do
    @problem.update!(tag_list: "graph, greedy")
    visit edit_problem_path(@problem)
    chips = tag_chips(:tag_list)
    assert_selector chips, count: 2

    find(TAG_ENTRY).send_keys("greedy", :enter)
    assert_selector chips, count: 2
    assert_equal ["graph", "greedy"], all(chips).map { |chip| chip_label(chip) }
  end

  test "an existing tag can be removed without a confirmation dialog" do
    assert_tag_can_be_removed(:tag_list)
  end

  test "an existing solution tag can be removed without a confirmation dialog" do
    assert_tag_can_be_removed(:solution_tag_list)
  end

  test "unchecking every banned compiler clears them" do
    problem = problems(:invisible)
    assert_not_empty problem.compilers
    visit edit_problem_path(problem)
    click_link "Judge Settings"

    uncheck compilers(:c99).name, allow_label_click: true
    click_button "Update Problem"

    assert_text "Problem was successfully updated."
    assert_empty problem.reload.compilers
  end

  test "help collapse toggles reveal their descriptions" do
    visit new_problem_path
    click_link "Judge Settings"
    # The summary code help only appears once a custom summary is selected.
    find("#problem_summary_type option[value='custom']").select_option

    %w[stagesDescription problemProgDescription scoringArgsDescription summaryDescription].each do |target|
      assert_selector "##{target}", visible: :hidden

      find("a[role=button][href='##{target}']").click
      # Wait for expansion to finish before clicking a help link below it.
      assert_selector "##{target}.collapse.show", visible: :visible
      assert_selector "a[role=button][href='##{target}'][aria-expanded=true]"
    end
  end

  test "an added sample testdatum uses the same layout as the existing one" do
    visit edit_problem_path(@problem)
    assert_selector "textarea.code-input[id$='_input']", count: 1

    click_link "Add sample testdatum"
    assert_selector "textarea.code-input[id$='_input']", count: 2

    existing_width, added_width = sample_input_widths
    assert_in_delta existing_width, added_width, existing_width * 0.05,
      "the added sample input should be as wide as the existing one"
  end

  private

  def assert_tag_can_be_removed(field)
    @problem.update!(field => "graph, greedy")
    visit edit_problem_path(@problem)
    chips = tag_chips(field)
    assert_selector chips, count: 2

    # Reject any unexpected confirmation. Removing the tag should not need one.
    page.execute_script("window.confirm = () => false")
    tag = find(chips, text: "greedy")
    tag.hover
    tag.find(".tagsinput-remove-link, .remove").click

    assert_no_selector chips, text: "greedy"
    assert_selector chips, text: "graph", count: 1
    click_button "Update Problem"
    assert_text "Problem was successfully updated."
    assert_equal ["graph"], @problem.reload.public_send(field).to_a
  end

  # The rendered tag chips of jquery.tagsinput or Tom Select.
  def tag_chips(field)
    "#problem_#{field}_tagsinput .tag, #problem_#{field} + .ts-wrapper .item"
  end

  # Chip text without the widget's remove control (an "x" link or a "×" button).
  def chip_label(chip)
    chip.evaluate_script(<<~JS)
      Array.from(this.childNodes)
        .filter((node) => node.nodeType === Node.TEXT_NODE || node.matches("span"))
        .map((node) => node.textContent)
        .join("")
        .replace(/\\u00a0/g, " ")
        .trim()
    JS
  end

  def sample_input_widths
    evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("textarea.code-input[id$='_input']"))
        .map((element) => element.getBoundingClientRect().width)
    JS
  end
end

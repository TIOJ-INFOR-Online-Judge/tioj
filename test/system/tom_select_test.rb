require "application_system_test_case"

class TomSelectTest < ApplicationSystemTestCase
  test "a select highlights its border like a focused text input while open" do
    sign_in users(:adminOne)
    visit edit_contest_path(contests(:four))
    page.execute_script("document.head.insertAdjacentHTML('beforeend', '<style>* { transition: none !important; }</style>')")

    select = find("#contest_contest_type + .ts-wrapper")
    idle_border = border_color(select)

    find_field("Title").click
    focused_border = border_color(find_field("Title"))
    refute_equal idle_border, focused_border

    select.find(".ts-control").click
    assert_selector ".ts-dropdown", visible: true
    assert_equal focused_border, border_color(select)
    assert_equal "pointer", select.find(".ts-control").evaluate_script("getComputedStyle(this).cursor")

    find("h4", text: "Editing contest").click
    assert_no_selector "#contest_contest_type + .ts-wrapper.focus"
    assert_equal idle_border, border_color(select)
  end

  private

  def border_color(element)
    element.evaluate_script("getComputedStyle(this).borderTopColor")
  end
end

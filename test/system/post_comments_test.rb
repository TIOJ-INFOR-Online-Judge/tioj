require "application_system_test_case"

class PostCommentsTest < ApplicationSystemTestCase
  test "hiding and reopening the comment editor preserves the draft" do
    sign_in users(:userOne)
    visit post_path(posts(:one))

    toggle = find_button("New Comment")
    toggle.click
    fill_in "comment_content", with: "Draft reply"
    # Bootstrap ignores toggle clicks while its open or close transition is running.
    assert_no_selector ".collapsing", visible: :all
    toggle.click
    assert_no_field "comment_content", visible: true
    assert_no_selector ".collapsing", visible: :all

    toggle.click
    assert_field "comment_content", with: "Draft reply"
  end
end

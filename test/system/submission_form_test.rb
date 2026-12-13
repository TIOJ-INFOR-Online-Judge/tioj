require "application_system_test_case"

class SubmissionFormTest < ApplicationSystemTestCase
  test "canceling non-UTF-8 upload confirmation keeps the submit button enabled" do
    submission = submissions(:ac)
    submission.update_self_with_subtask_result({})
    binary_code = "\xFF\xFE\x00".b
    submission.code_content.update!(code: binary_code)

    sign_in users(:adminOne)
    visit edit_submission_path(submission)

    dismiss_confirm(/Upload file is not set/) do
      find("#form-submit-button").click
    end

    # Wait past jquery-ujs's 13ms disableFormElements timeout to ensure the
    # button is never disabled when submission is canceled.
    sleep 0.05
    assert_current_path edit_submission_path(submission)
    assert_selector "#form-submit-button:not([disabled])"
    assert_equal binary_code, submission.code_content.reload.code

    fill_in "Code", with: "int main() { return 0; }"
    accept_confirm(/Upload file is not set/) do
      find("#form-submit-button").click
    end

    assert_current_path submission_path(submission)
    assert_text "Submission was successfully updated."
    assert_equal "int main() { return 0; }", submission.code_content.reload.code
  end
end

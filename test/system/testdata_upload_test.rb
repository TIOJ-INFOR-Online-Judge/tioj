require "application_system_test_case"

class TestdataUploadTest < ApplicationSystemTestCase
  test "single testdatum upload callbacks display progress and processing status" do
    sign_in users(:adminOne)
    visit new_problem_testdatum_path(problems(:one))

    # Stub the upload transport and drive the progress callback through both UI states.
    page.execute_script(<<~JS)
      window.ajaxUploadFunc = () => (url, data, onProgress) => {
        window.reportUploadProgress = onProgress;
        onProgress(false, { loaded: 50, total: 100, byterate: 10 });
      };
      $("#testdata-form").triggerHandler("submit");
    JS
    assert_selector "#progress-text", text: "50.00 %"
    find("#progress-fade").assert_matches_style(opacity: "1")

    page.execute_script("window.reportUploadProgress(true)")
    assert_selector "#progress-text", text: "Processing..."
  end

  test "batch upload validation failure keeps submit button enabled and stops jquery-ujs" do
    sign_in users(:adminOne)
    visit batch_new_problem_testdata_path(problems(:one))

    page.execute_script(<<~JS)
      window.remoteSubmitTriggered = false;
      $("#testdata-form").on("ajax:beforeSend", () => { window.remoteSubmitTriggered = true; });
    JS

    accept_alert "No input files." do
      find("#submit-button").click
    end

    # Wait past jquery-ujs's 13ms setTimeout that disables form elements on submit.
    sleep 0.05
    assert_selector "#submit-button:not([disabled])"
    assert_equal false, page.evaluate_script("window.remoteSubmitTriggered")
  end
end

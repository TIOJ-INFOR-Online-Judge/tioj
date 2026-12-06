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
    assert_animated_stripes("#progress-inner-bar")
  end

  test "batch testdata upload animates the compression and processing progress bars" do
    sign_in users(:adminOne)
    visit batch_new_problem_testdata_path(problems(:one))

    # Use a real file pair and compression, but keep the upload in its processing state.
    page.execute_script(<<~JS)
      const form = document.querySelector("#testdata-form");
      const fileInput = document.querySelector("#testdatum_testdata_file_list");
      const files = new DataTransfer();
      files.items.add(new File(["1"], "sample.in"));
      files.items.add(new File(["1"], "sample.out"));
      fileInput.files = files.files;
      fileInput.dispatchEvent(new Event("change", { bubbles: true }));

      const ajax = $.ajax;
      $.ajax = function(options) {
        if (options.url !== form.getAttribute("action")) {
          return ajax.apply(this, arguments);
        }
        const request = options.xhr();
        request.upload.onprogress({ lengthComputable: true, loaded: 1, total: 1 });
      };
      $(form).triggerHandler("submit");
    JS

    assert_selector "#progress-text-filezip", text: "File compression complete"
    find("#progress-fade-filezip").assert_matches_style(opacity: "1")
    assert_animated_stripes("#progress-inner-bar-filezip")

    assert_selector "#progress-text-update", text: "Processing..."
    assert_animated_stripes("#progress-inner-bar-update")
  end

  private

  def assert_animated_stripes(selector)
    style = find(selector).evaluate_script(<<~JS)
      ((bar) => {
        const { animationName, animationDuration, backgroundImage } = getComputedStyle(bar);
        return { animationName, animationDuration, backgroundImage };
      })(this)
    JS
    assert_match(/gradient/, style.fetch("backgroundImage"), "#{selector} should be striped")
    refute_equal "none", style.fetch("animationName"), "#{selector} stripes should animate"
    assert_operator style.fetch("animationDuration").to_f, :>, 0
  end
end

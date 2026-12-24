require "application_system_test_case"

class SubmissionMessagesTest < ApplicationSystemTestCase
  LONG_DIAGNOSTIC = (1..100).map { |line| "Diagnostic on line #{line}" }.join("\n").freeze

  test "long compiler diagnostics can be read without pushing the source several screens away" do
    submission = submissions(:ac)
    submission.update!(result: "CE", message: LONG_DIAGNOSTIC)

    sign_in users(:userOne)
    visit submission_path(submission)

    within "#ce-message" do
      disclosure = all("summary, [aria-expanded], button", minimum: 0).first
      disclosure&.click unless has_text?("Diagnostic on line 100", wait: 0)
      assert_text "Diagnostic on line 100"
      disclosure&.click
    end

    page.scroll_to(find("#ce-message"), align: :top)
    assert_selector "#user-code" do |source|
      source.evaluate_script("this.getBoundingClientRect().top < window.innerHeight")
    end
  end

  test "a user can expand a live judge message in its testdata row" do
    submission = submissions(:ac)
    submission.submission_testdata_results.delete_all
    submission.update_self_with_subtask_result(result: "queued")
    sign_in users(:userOne)
    visit submission_path(submission)
    assert_selector "#waiting-icon"
    assert_no_selector "#td-row-0 .indicator"
    assert_no_selector "#td-row-0[aria-expanded]"
    find("#td-row-0").click

    # Deliver the same payload the page receives from SubmissionChannel.
    page.execute_script(<<~JS, LONG_DIAGNOSTIC)
      updateSubmissionDetail({testdata: [{
        position: 0, time: "1.0", rss: 1000, score: "0", result: "WA",
        message_type: "text", message: arguments[0]
      }]});
    JS
    assert_selector "#td-row-0[aria-expanded='false']"
    assert_no_selector "#td-message-0", visible: true

    find("#td-row-0 .indicator").click
    assert_selector "#td-message-collapse-0.show"
    assert_selector "#td-message-0", text: "Diagnostic on line 100"
    assert_selector "#td-row-0[aria-expanded='true']"
    assert_selector "#testdata-results .card-header[aria-expanded='true']"

    find("#td-row-0 .indicator").click
    assert_selector "#td-row-0[aria-expanded='false']"
    assert_no_selector "#td-message-0", visible: true
  end

  test "a long judge message streamed in live scrolls inside the same box as after a reload" do
    submission = submissions(:ac)
    submission.submission_testdata_results.delete_all
    submission.update_self_with_subtask_result(result: "queued")
    sign_in users(:userOne)
    visit submission_path(submission)
    assert_selector "#waiting-icon"

    page.execute_script(<<~JS, LONG_DIAGNOSTIC)
      updateSubmissionDetail({testdata: [{
        position: 0, time: "1.0", rss: 1000, score: "0", result: "WA",
        message_type: "text", message: arguments[0]
      }]});
    JS
    find("#td-row-0 .indicator").click
    assert_selector "#td-message-0", text: "Diagnostic on line 1"
    live_height = assert_scrollable_message("live")

    # The judge stores the same result, so a reload renders the message from the server.
    submission.submission_testdata_results.create!(position: 0, result: "WA", time: 1, rss: 1000,
      score: 0, message_type: "text", message: LONG_DIAGNOSTIC)
    submission.update_self_with_subtask_result({})
    refresh
    find("#td-row-0 .indicator", visible: true).click
    assert_selector "#td-message-0", text: "Diagnostic on line 1"
    rendered_height = assert_scrollable_message("reloaded")
    assert_equal rendered_height, live_height
  end

  test "an admin can discover an existing message on another user's submission" do
    submission = submissions(:ac)
    submission_testdata_results(:ac_1).update!(message_type: "text", message: LONG_DIAGNOSTIC)
    submission.generate_subtask_result
    sign_in users(:adminOne)
    visit submission_path(submission)

    assert_no_selector "#td-message-0", visible: true
    find("#td-row-0 .indicator", visible: true).click
    assert_selector "#td-message-0", text: "Diagnostic on line 100"
  end

  test "a teammate sees no expander for a hidden judge message" do
    submission = submissions(:team_submission_one)
    submission.submission_testdata_results.create!(position: 0, result: "AC", time: 1, rss: 1000,
      score: 100, message_type: "text", message: "Judge details")
    submission.generate_subtask_result
    sign_in users(:userTwo)
    visit contest_submission_path(submission.contest, submission)

    assert_selector "#td-row-0"
    assert_no_selector "#td-row-0 .indicator"
    assert_no_text "Judge details"
  end

  test "overwriting a live testdata row replaces its verdict class and clears removed messages" do
    submission = submissions(:ac)
    submission.submission_testdata_results.delete_all
    submission.update_self_with_subtask_result(result: "queued")
    sign_in users(:userOne)
    visit submission_path(submission)
    assert_selector "#waiting-icon"

    page.execute_script(<<~JS)
      updateSubmissionDetail({testdata: [{
        position: 0, time: "1.0", rss: 1000, score: "0", result: "WA",
        message_type: "text", message: "Wrong line 1"
      }]});
    JS
    assert_selector "#td-row-0.table-wa"
    find("#td-row-0 .indicator").click
    assert_selector "#td-message-collapse-0.show"
    assert_selector "#td-message-0", text: "Wrong line 1"

    page.execute_script(<<~JS)
      updateSubmissionDetail({testdata: [{
        position: 0, time: "1.0", rss: 1000, score: "100", result: "AC"
      }]});
    JS
    assert_selector "#td-row-0.table-ac"
    assert_no_selector "#td-row-0.table-wa"
    assert_no_selector "#td-row-0 .indicator"
    assert_no_selector "#td-row-0[data-bs-toggle]"
    assert_no_selector "#td-row-0[aria-expanded]"
    assert_no_selector "#td-message-0", visible: true
    assert_equal "", find("#td-message-0", visible: :all).text(:all).strip

    page.execute_script(<<~JS)
      updateSubmissionDetail({testdata: [{
        position: 0, time: "1.0", rss: 1000, score: "0", result: "WA",
        message_type: "text", message: "Wrong line 2"
      }]});
    JS
    assert_selector "#td-row-0.table-wa[aria-expanded='false']"
    assert_no_selector "#td-message-0", visible: true
    find("#td-row-0 .indicator").click
    assert_selector "#td-message-collapse-0.show"
    assert_selector "#td-message-0", text: "Wrong line 2"
    assert_selector "#td-row-0[aria-expanded='true']"
  end

  test "live updates render zero time and memory on the submission detail page" do
    submission = submissions(:ac)
    submission.update_self_with_subtask_result(result: "queued", total_time: 123, total_memory: 456, score: 87)
    sign_in users(:userOne)
    visit submission_path(submission)
    assert_selector "#total-time", exact_text: "123"
    assert_selector "#total-memory", exact_text: "456"
    assert_selector "#total-score", exact_text: "87"

    page.execute_script(<<~JS)
      updateSubmissionDetail({result: "Validating", total_time: null, total_memory: null, score: null}, {disconnect() {}});
    JS
    assert_selector "#total-time", exact_text: "123"
    assert_selector "#total-memory", exact_text: "456"
    assert_selector "#total-score", exact_text: "87"

    page.execute_script(<<~JS)
      updateSubmissionDetail({result: "CE", total_time: 0, total_memory: 0, score: 0}, {disconnect() {}});
    JS
    assert_selector "#total-time", exact_text: "0"
    assert_selector "#total-memory", exact_text: "0"
    assert_selector "#total-score", exact_text: "0"
  end

  test "live updates render zero time and memory on the submissions list" do
    submission = submissions(:ac)
    submission.update_self_with_subtask_result(result: "queued", total_time: 123, total_memory: 456, score: 87)
    sign_in users(:userOne)
    visit submissions_path
    assert_selector "#time-#{submission.id}", exact_text: "123"
    assert_selector "#memory-#{submission.id}", exact_text: "456"
    assert_selector "#score-#{submission.id}", exact_text: "87"

    page.execute_script(<<~JS, submission.id)
      updateMultipleSubmissions({id: arguments[0], result: "Validating", total_time: null, total_memory: null, score: null});
    JS
    assert_selector "#time-#{submission.id}", exact_text: "123"
    assert_selector "#memory-#{submission.id}", exact_text: "456"
    assert_selector "#score-#{submission.id}", exact_text: "87"

    page.execute_script(<<~JS, submission.id)
      updateMultipleSubmissions({id: arguments[0], result: "CE", total_time: 0, total_memory: 0, score: 0});
    JS
    assert_selector "#time-#{submission.id}", exact_text: "0"
    assert_selector "#memory-#{submission.id}", exact_text: "0"
    assert_selector "#score-#{submission.id}", exact_text: "0"
  end

  private

  def assert_scrollable_message(rendering)
    box = find("#td-message-0 pre")
    height = box.evaluate_script("this.clientHeight")
    assert_operator height, :<, box.evaluate_script("this.scrollHeight"),
      "the #{rendering} message should overflow its box"
    assert_includes %w[auto scroll], box.evaluate_script("getComputedStyle(this).overflowY"),
      "the #{rendering} message should allow vertical scrolling"
    height
  end
end

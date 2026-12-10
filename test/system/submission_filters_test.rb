require "application_system_test_case"

class SubmissionFiltersTest < ApplicationSystemTestCase
  test "compiler filter submits the selected compiler ID" do
    compiler = compilers(:c99)
    assert_filter_submission("filter_compiler", compiler.name, compiler.id.to_s)
  end

  test "verdict filter submits the selected verdict code" do
    assert_filter_submission("filter_status", "Accepted", "AC")
  end

  test "submissions can be filtered by a suggested verdict or an unlisted verdict code" do
    assert_verdict_filters(submissions_path)
  end

  test "failed rejudges can be filtered by a suggested verdict or an unlisted verdict code" do
    settings = Rails.configuration.x.settings
    Rails.configuration.x.settings = settings.merge(old_submission_views: true)
    Rails.application.reload_routes!

    user = users(:userOne)
    sign_in user
    assert_verdict_filters(changed_submissions_user_path(user))
  ensure
    Rails.configuration.x.settings = settings
    Rails.application.reload_routes!
  end

  test "failed rejudge filters retain their values and allow removing a verdict" do
    settings = Rails.configuration.x.settings
    Rails.configuration.x.settings = settings.merge(old_submission_views: true)
    Rails.application.reload_routes!
    sign_in users(:adminOne)

    path = changed_submissions_user_path(users(:userOne))
    visit "#{path}?problem_id=#{problems(:one).id}&filter_status[]=WA&filter_status[]=TLE&all_user=1"
    assert_equal %w[AC WA TLE MLE OLE RE SIG CE].sort,
      all("#filter_status option", visible: :all).map(&:value).sort
    assert_equal "Select New Verdict", find("#filter_status", visible: :all)["placeholder"]
    assert_field "filter_problem", with: problems(:one).id.to_s
    assert_checked_field "all_user"
    within "#filter_status + .ts-wrapper" do
      assert_selector ".item[data-value=WA]"
      assert_selector ".item[data-value=TLE]"
      find(".item[data-value=WA] .remove").click
      assert_no_selector ".item[data-value=WA]"
      assert_selector ".item", count: 1
    end
    click_button "Filter"

    expected_query = URI.encode_www_form(
      "problem_id" => problems(:one).id,
      "filter_status[]" => "TLE",
      "all_user" => "1",
    )
    assert_current_path "#{path}?#{expected_query}"
    query = Rack::Utils.parse_nested_query(URI.parse(current_url).query)
    assert_equal ["TLE"], query["filter_status"]
    assert_equal problems(:one).id.to_s, query["problem_id"]
    assert_equal "1", query["all_user"]
    assert_selector "#filter_status + .ts-wrapper .item[data-value=TLE]"
  ensure
    Rails.configuration.x.settings = settings
    Rails.application.reload_routes!
  end

  test "multiple filter chips wrap cleanly without overlapping the dropdown chevron" do
    query = %w[AC WA TLE MLE].map { |v| "filter_status[]=#{v}" }.join("&")
    visit "#{submissions_path}?#{query}"

    wrapper = find("#filter_status + .ts-wrapper")
    control = wrapper.find(".ts-control")
    geometry = control.evaluate_script(<<~JS)
      (() => {
        const rect = this.getBoundingClientRect();
        const paddingRight = parseFloat(getComputedStyle(this).paddingRight);
        const maxItemRight = Math.max(
          ...Array.from(this.querySelectorAll(".item")).map((el) => el.getBoundingClientRect().right)
        );
        return {
          height: rect.height,
          contentRight: rect.right - paddingRight,
          paddingRight,
          maxItemRight,
        };
      })()
    JS

    assert_operator geometry["height"], :>, 35,
      "multiple selected chips should wrap onto multiple rows instead of clipping"
    assert_operator geometry["paddingRight"], :>=, 28,
      "control should reserve space for the Bootstrap select chevron"
    assert_operator geometry["maxItemRight"], :<=, geometry["contentRight"] + 1,
      "no chip should extend into the chevron area"

    wrapper_top = wrapper.evaluate_script("this.getBoundingClientRect().top")
    %w[#filter_username #filter_problem].each do |selector|
      top = find(selector).evaluate_script("this.getBoundingClientRect().top")
      assert_in_delta wrapper_top, top, 1,
        "#{selector} should stay top-aligned when the verdict filter wraps"
    end

    username_mid = find("#filter_username").evaluate_script("(() => { const r = this.getBoundingClientRect(); return r.top + r.height / 2; })()")
    button_mid = find("#quick_filter").evaluate_script("(() => { const r = this.getBoundingClientRect(); return r.top + r.height / 2; })()")
    assert_in_delta username_mid, button_mid, 2,
      "#quick_filter should stay centered with the first input row when the verdict filter wraps"
  end

  private

  def assert_verdict_filters(path)
    wrong_answer, judge_error = %w[WA JE].map do |verdict|
      submission = submissions(:ac).dup
      submission.update!(result: verdict, score: 0)
      submission.create_old_submission!(problem: submission.problem, result: "AC", score: 100)
      submission
    end

    visit path
    within(find("#filter_status", visible: :all).find(:xpath, "..")) do
      find("[role=combobox]").click
      assert_selector "[role=option]", exact_text: "Wrong Answer"
      page.send_keys("w", :enter)
    end
    click_button "Filter"

    assert_current_path(/\A#{Regexp.escape(path)}\?/)
    query = Rack::Utils.parse_nested_query(URI.parse(current_url).query)
    assert_equal ["WA"], query["filter_status"]
    assert_link wrong_answer.id.to_s, href: submission_path(wrong_answer)
    assert_no_link judge_error.id.to_s, href: submission_path(judge_error)

    visit "#{path}?filter_status[]=JE"
    assert_link judge_error.id.to_s, href: submission_path(judge_error)
    assert_no_link wrong_answer.id.to_s, href: submission_path(wrong_answer)
  end

  def assert_filter_submission(field, label, value)
    visit submissions_path
    within(find("select##{field}", visible: :all).find(:xpath, "..")) do
      find("[role=combobox]").click
      find("[role=option]", exact_text: label).click
    end
    click_button "Filter"

    assert_current_path(/\A#{Regexp.escape(submissions_path)}\?/)
    assert_equal [value], Rack::Utils.parse_nested_query(URI.parse(current_url).query)[field]
    assert_link submissions(:ac).id.to_s, href: submission_path(submissions(:ac))
  end
end

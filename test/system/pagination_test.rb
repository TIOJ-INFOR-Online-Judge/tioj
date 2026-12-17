require "application_system_test_case"

class PaginationTest < ApplicationSystemTestCase
  test "the gap between page numbers sits in the pagination bar" do
    # Enough submissions for the pager to skip pages between its window and the last pages.
    template = submissions(:ac).attributes.except("id")
    Submission.insert_all(Array.new(200) { template })
    visit submissions_path

    gap_text = Capybara.string(I18n.t("views.pagination.truncate")).text
    gap = measure_label(gap_text)
    page_one = measure_label("1")

    assert_in_delta page_one["center"], gap["center"], 3,
      "the gap should line up with the page numbers"
    refute_equal "rgba(0, 0, 0, 0)", gap["background"],
      "the gap should be drawn on the pagination bar, not leave a hole in it"
  end

  test "the problem ranklist pages with the shared pagination controls" do
    template = submissions(:ac).attributes.except("id")
    Submission.insert_all(Array.new(120) { template })
    visit ranklist_problem_path(problems(:one))

    pager = first(".ranklist-pager")
    assert_equal %w[1 2 3], pager.all(".pagination .page-item[data-page]").map(&:text)
    assert_selector "tbody tr", visible: true, count: 50

    pager.click_on "3"
    assert_selector ".ranklist-pager .page-item.active", text: "3", count: 2
    assert_selector "tbody tr", visible: true, count: 21
    assert_selector ".ranklist-pager .next.disabled", count: 2
    assert page.evaluate_script("document.activeElement.closest('.ranklist-pager') === document.querySelector('.ranklist-pager')"),
      "focus should stay in the clicked pager instead of jumping to the other one"

    first(".ranklist-pager .prev").click
    assert_selector ".ranklist-pager .page-item.active", text: "2", count: 2
    assert_equal "", URI(current_url).fragment.to_s

    first(".ranklist-pager .page-item.active a").send_keys(:arrow_right)
    assert_selector ".ranklist-pager .page-item.active", text: "3", count: 2
  end

  private

  def measure_label(text)
    find(".pagination li", exact_text: text).evaluate_script(<<~JS)
      (() => {
        const walker = document.createTreeWalker(this, NodeFilter.SHOW_TEXT,
          { acceptNode: node => node.textContent.trim() ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_SKIP });
        const label = walker.nextNode();
        const range = document.createRange();
        range.selectNodeContents(label);
        const rect = range.getBoundingClientRect();
        const center = rect.top + rect.height / 2;

        const bar = this.closest(".pagination");
        for (let el = label.parentElement; ; el = el.parentElement) {
          const background = getComputedStyle(el).backgroundColor;
          if (background !== "rgba(0, 0, 0, 0)" || el === bar) return { center, background };
        }
      })()
    JS
  end
end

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

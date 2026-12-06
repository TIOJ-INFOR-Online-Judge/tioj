require "application_system_test_case"

class ProblemCopyTest < ApplicationSystemTestCase
  NOTIFICATION = '[data-notify="container"], #notification-toast-container > .toast:not(#notification-toast-template)'

  test "an expired copy notification is removed and its toast is disposed" do
    problem = problems(:one)
    problem.sample_testdata.create!(input: "1", output: "1", display_type: :plaintext)
    visit problem_path(problem)

    # Stub clipboard access so the test does not depend on browser permissions.
    # Retain the node so we can check Bootstrap's registry after it leaves the DOM.
    page.execute_script(<<~JS, NOTIFICATION)
      const selector = arguments[0];
      Object.defineProperty(navigator, "clipboard", { value: { writeText: () => Promise.resolve() } });
      const observer = new MutationObserver(() => {
        const notification = document.querySelector(selector);
        if (!notification) return;
        window.copyNotification = notification;
        if (notification.matches(".toast")) {
          window.toastWasRegistered = Boolean($.fn.toast?.Constructor.getInstance(notification));
        }
        observer.disconnect();
      });
      observer.observe(document.body, { childList: true, subtree: true, attributes: true });
    JS
    find(".copy-group-btn", match: :first).click

    assert_selector "body", wait: 12 do
      page.evaluate_script("Boolean(window.copyNotification) && !window.copyNotification.isConnected")
    end

    # Bootstrap 3's notification is not a Toast component and has no instance to dispose.
    if page.evaluate_script("window.copyNotification.matches('.toast')")
      assert page.evaluate_script("window.toastWasRegistered"), "the toast should be registered when shown"
      assert_nil page.evaluate_script("$.fn.toast.Constructor.getInstance(window.copyNotification)"),
        "the expired toast should not remain in the component registry"
    end
  end
end

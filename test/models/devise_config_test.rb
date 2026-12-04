require "test_helper"

class DeviseConfigTest < ActiveSupport::TestCase
  test "paranoid mode hides whether an email exists" do
    assert Devise.paranoid
  end
end

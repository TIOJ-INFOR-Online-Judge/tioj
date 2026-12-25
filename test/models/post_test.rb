require "test_helper"

class PostTest < ActiveSupport::TestCase
  test "post_type must be valid or nil" do
    post = posts(:one)
    ["bogus", "99"].each do |value|
      post.post_type = value
      assert_not post.valid?
      assert_equal [:post_type], post.errors.attribute_names
    end
    [nil, "issue"].each { |value| assert post.update(post_type: value) }
  end
end

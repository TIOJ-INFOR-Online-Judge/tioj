require "test_helper"

class PostsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @post = posts(:one)
  end

  test "author should update own post" do
    sign_in users(:userOne)
    patch post_url(@post), params: { post: { title: "Updated", content: "Updated content", post_type: "discuss" } }
    assert_redirected_to posts_path
    @post.reload
    assert_equal "Updated", @post.title
  end

  test "update should ignore user_id param" do
    sign_in users(:userOne)
    other_user = users(:userTwo)
    patch post_url(@post), params: { post: { title: "Hacked", user_id: other_user.id, post_type: "discuss" } }
    @post.reload
    assert_equal users(:userOne).id, @post.user_id
  end

  test "user should not update other users post" do
    sign_in users(:userTwo)
    patch post_url(@post), params: { post: { title: "Hijacked", post_type: "discuss" } }
    assert_no_permission
  end

  test "unauthenticated user should not update post" do
    patch post_url(@post), params: { post: { title: "Hijacked", post_type: "discuss" } }
    assert_login_needed
  end

  test "admin should update any post" do
    sign_in users(:adminOne)
    patch post_url(@post), params: { post: { title: "Admin Edit", post_type: "discuss" } }
    assert_redirected_to posts_path
    @post.reload
    assert_equal "Admin Edit", @post.title
  end

  test "problem posts of invisible problem are not found for non-admin" do
    problem = problems(:invisible)
    problem.posts.create!(title: "Hidden", content: "x", user: users(:userOne), global_visible: true, post_type: :discuss)
    get problem_posts_url(problem)
    assert_response :not_found
    sign_in users(:userOne)
    get problem_posts_url(problem)
    assert_response :not_found
    sign_in users(:adminOne)
    get problem_posts_url(problem)
    assert_response :success
  end

  test "global posts hide issues of non-public problems from non-admin" do
    problems(:invisible).posts.create!(title: "HiddenIssue", content: "x", user: users(:userOne), global_visible: true, post_type: :issue)
    get posts_url
    assert_no_match "HiddenIssue", response.body
    sign_in users(:adminOne)
    get posts_url
    assert_match "HiddenIssue", response.body
  end

  test "create and update ignore page param" do
    sign_in users(:userOne)
    post posts_url, params: { post: { title: "T", content: "C", post_type: "discuss", page: "1" } }
    assert_redirected_to posts_path
    patch post_url(@post), params: { post: { title: "U", post_type: "discuss", page: "1" } }
    assert_redirected_to posts_path
  end

  test "update ignores comments_attributes" do
    comment = @post.comments.create!(user: users(:userTwo), title: "orig", content: "orig")
    sign_in users(:userOne)
    patch post_url(@post), params: { post: { title: "U", post_type: "discuss", comments_attributes: [{ id: comment.id, content: "hacked" }] } }
    assert_equal "orig", comment.reload.content
  end

  test "single contest post create requires running contest" do
    { contests(:four) => 1, contests(:one) => 0 }.each do |contest, diff|
      ContestRegistration.find_or_create_by!(user: users(:userOne), contest: contest) { |r| r.approved = true }
      post sign_in_post_single_contest_url(contest), params: { user: { username: "userOne", password: "userOne" } }
      assert_difference "Post.count", diff do
        post single_contest_posts_url(contest), params: { post: { title: "T", content: "C" } }
      end
    end
  end
end

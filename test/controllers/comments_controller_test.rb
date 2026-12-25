require "test_helper"

class CommentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @post = posts(:one)
    @other = posts(:two)
    @comment = @post.comments.create!(user: users(:userOne), title: "Hi", content: "First comment")
  end

  test "comment is scoped to its post" do
    sign_in users(:userOne)
    get post_comment_url(@other, @comment)
    assert_response :not_found
    sign_in users(:userOne)
    patch post_comment_url(@other, @comment), params: { comment: { content: "x" } }
    assert_response :not_found
    assert_equal "First comment", @comment.reload.content
  end

  test "invalid contest comment create uses the contest layout" do
    sign_in users(:adminOne)
    contest = contests(:four)
    contest_post = contest.posts.create!(title: "T", content: "C", user: users(:adminOne), global_visible: true, post_type: :discuss)
    post contest_post_comments_url(contest, contest_post), params: { comment: { title: "a" * 31, content: "x" } }
    assert_select "a[href=?]", contest_posts_path(contest), text: "Q & A"
  end

  test "new comment page links back to the post list" do
    sign_in users(:userOne)
    get new_post_comment_url(@post)
    assert_response :success
    assert_select "a[href=?]", posts_path, text: "Back"
  end

  test "invalid comment re-renders the form with errors" do
    sign_in users(:userOne)
    assert_no_difference("Comment.count") do
      post post_comments_url(@post), params: { comment: { title: "x" * 31, content: "Too long a title" } }
    end
    assert_response :success
    assert_select "form[action=?]", post_comments_path(@post)
    assert_select "input[name='comment[title]'][value=?]", "x" * 31
  end

  test "user should not edit other users comment" do
    sign_in users(:userTwo)
    get edit_post_comment_url(@post, @comment)
    assert_no_permission
  end

  test "user should not update other users comment" do
    sign_in users(:userTwo)
    patch post_comment_url(@post, @comment), params: { comment: { content: "Hijacked" } }
    assert_no_permission
    assert_equal "First comment", @comment.reload.content
  end

  test "user should not delete other users comment" do
    sign_in users(:userTwo)
    assert_no_difference("Comment.count") do
      delete post_comment_url(@post, @comment)
    end
    assert_no_permission
  end

  test "author should update own comment" do
    sign_in users(:userOne)
    patch post_comment_url(@post, @comment), params: { comment: { content: "Edited" } }
    assert_redirected_to posts_path
    assert_equal "Edited", @comment.reload.content
  end

  test "author and post cannot be set through params" do
    sign_in users(:userOne)
    patch post_comment_url(@post, @comment), params: { comment: { content: "Edited", user_id: users(:userTwo).id, post_id: @other.id } }
    assert_redirected_to posts_path
    assert_equal ["Edited", users(:userOne), @post], @comment.reload.then { |c| [c.content, c.user, c.post] }
  end

  test "comment forms of a problem post keep its scope" do
    user, problem = users(:adminOne), problems(:one)
    sign_in user
    commented = problem.posts.create!(title: "T", content: "C", user: user, post_type: :discuss)
    comment = commented.comments.create!(user: user, title: "T", content: "C")

    get edit_problem_post_comment_path(problem, commented, comment)
    assert_select "form[action=?]", problem_post_comment_path(problem, commented, comment)
    get new_problem_post_comment_path(problem, commented)
    assert_select "form[action=?]", problem_post_comments_path(problem, commented)
  end
end

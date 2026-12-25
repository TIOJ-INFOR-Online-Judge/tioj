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

  test "contest questions require permission to submit" do
    contest = contests(:two)
    approved, pending, unregistered = users(:userOne), users(:userTwo), users(:userThree)
    ContestRegistration.create!(contest: contest, user: approved, approved: true)
    ContestRegistration.create!(contest: contest, user: pending, approved: false)

    assert_can_ask contest, approved
    assert_can_ask contests(:one), unregistered
    assert_can_ask contest, users(:adminOne)
    assert_cannot_ask contest, pending
    assert_cannot_ask contest, unregistered
  end

  test "contest questions before the start follow allow_qa_before_start" do
    contest = contests(:two)
    contest.update!(register_mode: :no_register)
    assert_can_ask contest, users(:userOne)

    contest.update!(allow_qa_before_start: false)
    assert_can_ask contest, users(:adminOne)
    assert_cannot_ask contest, users(:userOne)

    contest.update!(start_time: 1.hour.ago, register_before: 1.hour.ago)
    assert_can_ask contest, users(:userOne)
  end

  test "post without a title can be edited" do
    @post.update_column(:title, nil)
    sign_in users(:userOne)
    get edit_post_url(@post)
    assert_response :success
  end

  test "post links of a problem keep its scope" do
    user, problem = users(:userOne), problems(:one)
    links = %i[discuss issue].to_h do |type|
      post = problem.posts.create!(title: "T", content: "C", user: user, global_visible: true, post_type: type)
      [problem_post_path(problem, post), edit_problem_post_path(problem, post)]
    end

    sign_in user
    get problem_posts_url(problem)
    assert_equal links.keys.sort, css_select("a").select { |a| a.text == "View Post" }.map { |a| a[:href] }.sort
    assert_equal links.values.sort, css_select("a").select { |a| a.text == "Edit Post" }.map { |a| a[:href] }.sort
    links.to_a.flatten.each do |path|
      get path
      assert_response :success
    end
  end

  test "single contest posts have no link to a post page" do
    contest = sign_in_to_single_contest
    contest.posts.create!(title: "Announced", content: "C", user: users(:adminOne), global_visible: true, post_type: :discuss)
    get single_contest_posts_url(contest)
    assert_match "Announced", response.body
    assert_select "a", text: "View Post", count: 0
  end

  test "new post page links back to the list of the same scope" do
    sign_in users(:userOne)
    {
      new_problem_post_url(problems(:one)) => problem_posts_path(problems(:one)),
      new_contest_post_url(contests(:one)) => contest_posts_path(contests(:one)),
    }.each do |page, list|
      get page
      assert_select "a[href=?]", list, text: "Back"
    end

    contest = sign_in_to_single_contest
    get new_single_contest_post_url(contest)
    link = css_select("a").find { |a| a.text == "Back" }
    assert_not link[:href].start_with?("/")
    assert_equal single_contest_posts_path(contest), URI.join(new_single_contest_post_url(contest), link[:href]).path
  end

  test "guests cannot edit posts and comments without a user" do
    [nil, problems(:one)].each do |postable|
      record, comment = create_post_with_comment(users(:userOne), postable, true)
      [record, comment].each { |x| x.update_columns(user_id: nil) }
      get polymorphic_path([*postable, record])
      assert_equal({ "post" => ["deleted account", false], "comment" => ["deleted account", false] }, shown_authors)
    end
  end

  private

  def assert_can_ask(contest, user)
    sign_in user
    get contest_posts_url(contest)
    assert_select "a[href='#{new_contest_post_path(contest)}']", 1
    get new_contest_post_url(contest)
    assert_response :success
    assert_difference "contest.posts.count", 1 do
      post contest_posts_url(contest), params: { post: { title: "T", content: "C" } }
    end
  end

  def assert_cannot_ask(contest, user)
    sign_in user
    assert_no_difference "contest.posts.count" do
      post contest_posts_url(contest), params: { post: { title: "T", content: "C" } }
    end
    assert_redirected_to contest_posts_url(contest)
    assert_predicate flash[:alert], :present?
    get new_contest_post_url(contest)
    assert_redirected_to contest_posts_url(contest)
    get contest_posts_url(contest)
    assert_response :success
    assert_select "a[href='#{new_contest_post_path(contest)}']", 0
  end

  def create_post_with_comment(user, postable, user_visible)
    record = Post.create!(title: "T", content: "C", user:, postable:, global_visible: true, user_visible:, post_type: :discuss)
    [record, record.comments.create!(title: "T", content: "C", user:, user_visible:)]
  end

  def shown_authors
    css_select(".post_footer, .comment_footer").to_h do |footer|
      [footer[:class][/\w+(?=_footer)/], [footer.text.strip.split(" - ").first, footer.parent.xpath("./a[starts-with(., 'Edit')]").any?]]
    end
  end

  def sign_in_to_single_contest
    contests(:four).tap do |contest|
      post sign_in_post_single_contest_url(contest), params: { user: { username: "userOne", password: "userOne" } }
    end
  end
end

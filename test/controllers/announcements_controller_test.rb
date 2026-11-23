require "test_helper"

class AnnouncementsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @announcement = announcements(:one)
  end

  test "should get index" do
    sign_in users(:adminOne)
    get announcements_url
    assert_response :success
  end

  test "should create announcement" do
    sign_in users(:adminOne)
    assert_difference("Announcement.count") do
      post announcements_url, params: { announcement: { body: @announcement.body, title: @announcement.title } }
    end

    assert_redirected_to announcements_url
  end

  test "should list announcements as JSON" do
    sign_in users(:adminOne)
    get announcements_url(format: :json)
    assert_response :success

    titles = response.parsed_body.map { |announcement| announcement["title"] }
    assert_equal %w[MyString1 MyString2], titles.sort
    assert response.parsed_body.all? { |announcement| announcement["url"].present? }
  end

  test "should get edit" do
    sign_in users(:adminOne)
    get edit_announcement_url(@announcement)
    assert_response :success
  end

  test "should update announcement" do
    sign_in users(:adminOne)
    patch announcement_url(@announcement), params: { announcement: { body: @announcement.body, title: @announcement.title } }
    assert_redirected_to announcements_url
  end

  test "should destroy announcement" do
    sign_in users(:adminOne)
    assert_difference("Announcement.count", -1) do
      delete announcement_url(@announcement)
    end

    assert_redirected_to announcements_url
  end

  test "normal user should not access announcement" do
    sign_in users(:userOne)

    get announcements_url
    assert_response :redirect
    post announcements_url, params: { announcement: { body: @announcement.body, title: @announcement.title } }
    assert_response :redirect
    patch announcement_url(@announcement), params: { announcement: { body: @announcement.body, title: @announcement.title } }
    assert_response :redirect
    delete announcement_url(@announcement)
    assert_response :redirect
  end

  test "non-admin cannot probe announcement ids" do
    sign_in users(:userOne)
    patch announcement_url(id: 0), params: { announcement: { title: "x" } }
    assert_redirected_to root_url
    get edit_announcement_url(id: 0)
    assert_redirected_to root_url
  end

  test "invalid contest announcement create uses the contest layout" do
    sign_in users(:adminOne)
    contest = contests(:four)
    post contest_announcements_url(contest), params: { announcement: { title: "t", body: "a" * 256 } }
    assert_select "a[href=?]", contest_posts_path(contest), text: "Q & A"
  end

  test "overlong announcement is rejected" do
    sign_in users(:adminOne)
    assert_no_difference("Announcement.count") do
      post announcements_url, params: { announcement: { title: "t", body: "a" * 256 } }
    end
    assert_response :success
  end
end

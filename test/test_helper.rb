ENV["RAILS_ENV"] ||= "test"
require File.expand_path('../../config/environment', __FILE__)
require 'rails/test_help'

Selenium::WebDriver.logger.output = 'tmp/selenium.log'

class ActiveSupport::TestCase
  ActiveRecord::Migration.check_all_pending!

  # Run tests in parallel with specified workers
  parallelize(workers: :number_of_processors)

  # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
  fixtures :all

  # Add more helper methods to be used by all tests here...
  def insert_hidden_problems(count)
    Problem.insert_all!(Array.new(count) { problems(:invisible).attributes.except("id", "tag_list", "solution_tag_list") })
    Problem.where(name: problems(:invisible).name).where.not(id: problems(:invisible).id).ids
  end
end

module SystemSignInHelper
  def sign_in(user)
    visit '/users/sign_in'
    # username same as password since we can't store plain password in fixtures
    fill_in "Username", with: user.username
    fill_in "Password", with: user.username

    click_button "Sign in" 
    assert_text "Signed in successfully"
  end

  def sign_in_admin(user)
    visit '/admin/login'
    # username same as password since we can't store plain password in fixtures
    fill_in "Username", with: user.username
    fill_in "Password", with: user.username

    click_button "Login"
    assert_text "Signed in successfully"
  end
end

module TemporaryAvatars
  def before_setup
    @tmp = Dir.mktmpdir
    # version classes remember their own root
    @avatar_uploaders = [AvatarUploader, *AvatarUploader.versions.values.map { |x| x.build(AvatarUploader) }]
    @avatar_root = AvatarUploader.root
    @avatar_uploaders.each { |x| x.root = @tmp }
    super
  end

  def after_teardown
    super
    @avatar_uploaders.each { |x| x.root = @avatar_root }
    FileUtils.rm_rf(@tmp)
  end
end

class ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  def switch_user(user, single_contest: nil)
    Warden.test_reset!
    reset!
    return unless user
    return sign_in(user) unless single_contest
    post sign_in_post_single_contest_url(single_contest), params: { user: { username: user.username, password: user.password || user.username } }
  end

  def assert_form_errors(*messages)
    assert_response :success
    assert_equal messages, css_select(".alert-danger li").map(&:text)
  end

  def assert_no_permission
    assert_response :redirect
    assert_equal flash[:alert], 'Insufficient User Permissions.'
  end

  def assert_denied(path, message)
    assert_redirected_to path
    assert_equal message, flash[:alert]
  end

  def assert_login_needed
    assert_redirected_to '/users/sign_in'
  end
end

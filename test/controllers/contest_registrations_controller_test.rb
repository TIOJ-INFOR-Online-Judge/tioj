require "test_helper"

class ContestRegistrationsControllerTest < ActionDispatch::IntegrationTest
  include TemporaryAvatars

  setup do
    @contest = contests(:one)
    @batch_new_params = {contest_registrations_controller_create_form: {
      num_start: 1,
      num_end: 3,
      username_format: 'user%d',
      nickname_format: 'user%d',
      password_length: 6,
    }}
  end

  test "should get index" do
    sign_in users(:adminOne)
    get contest_contest_registrations_url(@contest)
    assert_response :success
  end

  test "registered teams table keeps every member row in one body" do
    contest = contests(:four)
    sign_in users(:adminOne)
    get contest_contest_registrations_url(contest)
    assert_response :success

    # Parse like a browser does: a stray </tbody> splits later rows into implicit bodies.
    document = Nokogiri::HTML5(response.body)
    table = document.xpath("//table[.//*[normalize-space()='Unregister All']]").first
    assert table, "registered teams table should be rendered"

    member_rows = table.css("tr").select { |row| row.at_css("a[data-method='patch']") }
    assert_equal 2, member_rows.size
    assert_equal 1, table.css("tbody").size
    assert_equal 1, member_rows.map(&:parent).uniq.size
  end

  test "should get new" do
    sign_in users(:adminOne)
    get batch_new_contest_contest_registrations_url(@contest)
    assert_response :success
  end

  test "batch create and delete contest users" do
    sign_in users(:adminOne)
    assert_difference("ContestUser.count", 3) do
      post batch_new_contest_contest_registrations_url(@contest), params: @batch_new_params
    end
    assert_response :success

    assert_difference("ContestUser.count", -3) do
      post batch_op_contest_contest_registrations_url(@contest), params: {action_type: 'delete_contest_users'}
    end
    assert_redirected_to contest_contest_registrations_url(@contest)
  end

  test "visibility correct" do
    sign_in users(:userOne)
    get contest_contest_registrations_url(@contest)
    assert_no_permission

    get batch_new_contest_contest_registrations_url(@contest)
    assert_no_permission
  end

  test "non-admin is redirected to contest page" do
    sign_in users(:userOne)
    get contest_contest_registrations_url(@contest)
    assert_redirected_to contest_url(@contest)
  end

  test "index with multiple teams and unapproved registrations" do
    sign_in users(:adminOne)
    @contest.update_column(:max_team_size, -1)
    ContestRegistration.create!(contest: @contest, user: users(:userOne), approved: false, team: teams(:one))
    ContestRegistration.create!(contest: @contest, user: users(:userTwo), approved: false)
    get contest_contest_registrations_url(@contest)
    assert_response :success
  end

  test "invalid regex registration" do
    sign_in users(:adminOne)
    post contest_contest_registrations_url(@contest), params: {use_regex: '1', username: '('}
    assert_redirected_to contest_contest_registrations_url(@contest)
    assert flash[:alert].present?
    assert_no_difference 'ContestRegistration.count' do
      post contest_contest_registrations_url(@contest), params: {use_regex: '1'}
    end
    assert_redirected_to contest_contest_registrations_url(@contest)
    assert_equal 'Invalid regular expression.', flash[:alert]
  end

  test "slow regex registration is bounded" do
    sign_in users(:adminOne)
    users(:userOne).update_column(:username, "a" * 30 + "!")
    Timeout.timeout(10) do
      post contest_contest_registrations_url(@contest), params: {use_regex: '1', username: '^(a|a)*\\1$'}
    end
    assert_equal 'Invalid regular expression.', flash[:alert]
  end

  def csv_form(rows)
    file = Tempfile.new(['accounts', '.csv'])
    file.write(CSV.generate {|csv| csv << %w[username nickname password]; rows.each {|r| csv << r}})
    file.close
    {contest_registrations_controller_create_form: {account_file: Rack::Test::UploadedFile.new(file.path, 'text/csv')}}
  end

  test "csv batch create rolls back on invalid row" do
    sign_in users(:adminOne)
    assert_no_difference("ContestUser.count") do
      post batch_new_contest_contest_registrations_url(@contest), params: csv_form([%w[csvaaa aaa pass1234], %w[csvbbb toolongnickname123 pass1234]])
    end
  end

  test "csv batch create rejects too many rows" do
    sign_in users(:adminOne)
    assert_no_difference("ContestUser.count") do
      post batch_new_contest_contest_registrations_url(@contest), params: csv_form((1..1025).map {|i| ["csv#{i}", "n#{i}", 'pass1234']})
    end
  end

  test "batch create rejects a string instead of an uploaded avatar" do
    sign_in users(:adminOne)
    Dir.mktmpdir do |dir|
      zip = File.join(dir, 'avatars.zip')
      Zip::File.open(zip, create: true) {|z| z.get_output_stream('unrelated.png') {|f| f.write('x')}}
      [zip, ''].each do |value|
        assert_no_difference("ContestUser.count") do
          post batch_new_contest_contest_registrations_url(@contest),
            params: @batch_new_params.deep_merge(contest_registrations_controller_create_form: {avatar: value})
        end
        assert_response :success
        assert_match 'Avatar is not an uploaded file', response.body
      end
    end
  end

  # test "should destroy contest_registration" do
  #   assert_difference("ContestRegistration.count", -1) do
  #     delete contest_registration_url(@contest_registration)
  #   end

  #   assert_redirected_to contest_registrations_url
  # end
end

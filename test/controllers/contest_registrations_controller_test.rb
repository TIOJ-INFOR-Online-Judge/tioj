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

  test "re-registering reports that the user is already registered" do
    sign_in users(:adminOne)
    params = {username: users(:userOne).username}
    post contest_contest_registrations_url(@contest), params: params
    assert_equal "User was successfully registered.", flash[:notice]
    post contest_contest_registrations_url(@contest), params: params
    assert_redirected_to contest_contest_registrations_url(@contest)
    assert_equal "User already registered.", flash[:alert]
    assert_equal 1, @contest.contest_registrations.count
  end

  test "approval is set explicitly" do
    sign_in users(:adminOne)
    registration = contest_registrations(:one)
    url = contest_contest_registration_url(registration.contest, registration)
    [true, true, false, false].each do |approved|
      patch url, params: {contest_registration: {approved: approved}}
      assert_redirected_to contest_contest_registrations_url(registration.contest)
      assert_equal approved, registration.reload.approved
    end
    { true => "Unregister", false => "Approve" }.each do |approved, label|
      registration.update!(approved: approved)
      get contest_contest_registrations_url(registration.contest)
      assert_select "a[data-method=patch][href=?]", contest_contest_registration_path(registration.contest, registration, contest_registration: {approved: !approved}), label
    end
    patch url, params: {contest_registration: {approved: true}}, as: :json
    patch url, params: {contest_registration: {approved: false}}, as: :json
    assert_not registration.reload.approved

    [{}, {contest_registration: {approved: ""}}, {contest_registration: {other: "1"}}, {contest_registration: "1"}].each do |params|
      assert_no_changes -> { registration.reload.approved } do
        sign_in users(:adminOne)
        patch url, params: params
      end
      assert_response :bad_request
    end
  end

  test "users and teams are unregistered separately" do
    sign_in users(:adminOne)
    contest = contests(:four)
    ContestRegistration.create!(contest: contest, user: users(:userThree), approved: true)
    approved = -> { contest.contest_registrations.reload.group_by { |x| x.team_id.present? }.transform_values { |x| x.map(&:approved).uniq } }

    get contest_contest_registrations_url(contest)
    assert_equal %w[unregister_all_users unregister_all_teams], css_select("input[name=action_type]").map { |x| x[:value] }.grep(/unregister/)

    post batch_op_contest_contest_registrations_url(contest), params: {action_type: 'unregister_all'}
    assert_equal "Invalid action.", flash[:alert]
    assert_equal({true => [true], false => [true]}, approved.call)

    post batch_op_contest_contest_registrations_url(contest), params: {action_type: 'unregister_all_teams'}
    assert_equal({true => [false], false => [true]}, approved.call)

    contest.contest_registrations.update_all(approved: true)
    post batch_op_contest_contest_registrations_url(contest), params: {action_type: 'unregister_all_users'}
    assert_equal({true => [true], false => [false]}, approved.call)
  end

  test "csv batch create rejects empty usernames and nicknames" do
    sign_in users(:adminOne)
    [nil, ""].each do |value|
      {[value, 'bbb', 'pass1234'] => "Username can't be blank", ['csvbbb', value, 'pass1234'] => "Nickname can't be blank"}.each do |row, message|
        assert_no_difference("ContestUser.count") do
          post batch_new_contest_contest_registrations_url(@contest), params: csv_form([%w[csvaaa aaa pass1234], row])
        end
        assert_response :success
        assert_select ".alert-danger li", message
      end
    end
  end

  test "csv batch create rejects empty passwords" do
    sign_in users(:adminOne)
    [nil, "", " "].each do |password|
      assert_no_difference("ContestUser.count") do
        post batch_new_contest_contest_registrations_url(@contest), params: csv_form([%w[csvaaa aaa pass1234], ['csvbbb', 'bbb', password]])
      end
      assert_response :success
      assert_select ".alert-danger li", "Password can't be blank"
    end
  end

  test "contest user password must match its confirmation" do
    sign_in users(:adminOne)
    user = ContestUser.create!(contest: @contest, username: 'contestant', nickname: 'contestant', password: 'pass1234')
    update = ->(**params) { patch edit_contest_contest_user_url(@contest, user), params: {contest_user: params}; user.reload }

    [%w[newpass1 other], ['newpass1', ''], ['', 'newpass1']].each do |password, confirmation|
      update.(password: password, password_confirmation: confirmation)
      assert_response :success
      assert_select ".alert-danger li", /Password confirmation doesn't match/
      assert user.valid_password?('pass1234')
    end
    update.(nickname: 'renamed', password: '', password_confirmation: '')
    assert_equal 'renamed', user.nickname
    assert user.valid_password?('pass1234')
    update.(password: 'newpass1', password_confirmation: 'newpass1')
    assert user.valid_password?('newpass1')
  end

  def form_params(**fields)
    {contest_registrations_controller_create_form: @batch_new_params.values[0].merge(fields)}
  end

  def batch_create(**fields)
    sign_in users(:adminOne)
    post batch_new_contest_contest_registrations_url(@contest), params: form_params(**fields)
    assert_response :success
    css_select(".alert-danger li").map(&:text)
  end

  test "formats are not expanded when the number limits fail" do
    expanded = 0
    format = "user%d".dup
    format.define_singleton_method(:%) { |x| expanded += 1; super(x) }
    [[1, 2000], [0, 10], [10, 1], ["x", 10], [1, "x"], [nil, nil], [1, nil], [nil, 1]].each do |num_start, num_end|
      form = ContestRegistrationsController::CreateForm.new(
        num_start: num_start, num_end: num_end, username_format: format, nickname_format: format, password_length: 6)
      assert_not form.valid?
      assert_equal 0, expanded
      assert_empty form.errors.attribute_names - [:num_start, :num_end]
    end
  end

  test "missing and invalid batch create fields are form errors" do
    assert_no_difference("ContestUser.count") do
      assert_equal ["Username format can't be blank"], batch_create(username_format: "")
      assert_equal ["Nickname format can't be blank"], batch_create(nickname_format: "")
      assert_equal ["Password length must be greater than or equal to 4"], batch_create(password_length: -1)
      ["user%d%1000d", "user%%%.1000f", "user%1$0100d", "u%d" * 11, "%s%s", "%<a>d"].each do |format|
        assert_equal ["Username format is not a valid format string"], batch_create(username_format: format)
      end
      sign_in users(:adminOne)
      post batch_new_contest_contest_registrations_url(@contest), params: {contest_registrations_controller_create_form: {num_start: 1, num_end: 3, password_length: 6}}
      assert_response :success
    end
    assert_empty batch_create(username_format: "user2024_%02d", nickname_format: "%%100_%d")
  end

  test "batch create shows a success notice only once" do
    batch_create
    assert_match "Contest users were successfully created.", response.body
    get contest_contest_registrations_url(@contest)
    assert_no_match "Contest users were successfully created.", response.body
  end

  def csv_upload(content)
    Rack::Test::UploadedFile.new(StringIO.new(content), 'text/csv', original_filename: 'accounts.csv')
  end

  test "csv is read as UTF-8 with an optional BOM" do
    csv = "username,nickname,password\ncsvaaa,參賽者一號,pass1234\n"
    [csv, "\uFEFF" + csv].each do |content|
      assert_empty batch_create(account_file: csv_upload(content))
      assert_match "參賽者一號", css_select(".copy-group-code").text
      assert_equal ["參賽者一號"], @contest.contest_users.reload.destroy_all.map(&:nickname)
    end
    [csv.encode("Big5"), csv.encode("UTF-16")].each do |content|
      assert_no_difference("ContestUser.count") do
        assert_equal ["Account file is not encoded in UTF-8"], batch_create(account_file: csv_upload(content))
      end
    end
  end

  def assert_no_temporary_directories
    tmpdir = ENV['TMPDIR']
    ENV['TMPDIR'] = work = File.join(@tmp, 'work')
    Dir.mkdir(work)
    yield
    assert_empty Dir.children(work).select { |x| File.directory?(File.join(work, x)) }
  ensure
    ENV['TMPDIR'] = tmpdir
  end

  def avatar_zip(files)
    path = File.join(@tmp, "#{SecureRandom.hex(6)}.zip")
    Zip::File.open(path, create: true) { |z| files.each { |name, content| z.get_output_stream(name) { |f| f.write(content) } } }
    Rack::Test::UploadedFile.new(path, 'application/zip')
  end

  test "avatars can be a zip with an image per user" do
    assert_no_temporary_directories do
      contents = %w[favicon-16x16.png favicon-32x32.png favicon-contest-32x32.png].map { |x| Rails.public_path.join('images', x).binread }
      zip = avatar_zip({
        'user1.png' => contents[0], 'user2.png' => contents[1], 'user3.png' => contents[2],
        '../user1.png' => 'x', '../escaped.png' => 'x', 'user1.d/evil' => 'x', 'other.png' => 'x', 'user1' => 'x',
      })
      assert_empty batch_create(avatar: zip)
      stored = @contest.contest_users.reload.order(:username).map do |x|
        assert [x.avatar, *x.avatar.versions.values].all? { |file| file.path.start_with?(@tmp) && File.exist?(file.path) }
        File.binread(x.avatar.path)
      end
      assert_equal contents, stored
      assert_empty Dir.glob("#{@tmp}/**/{escaped.png,evil}")
    end
  end

  test "invalid avatar archives are form errors and leave no files" do
    assert_no_temporary_directories do
      image = Rails.public_path.join('images', 'favicon-16x16.png').binread
      valid = %w[user1.png user2.png user3.png].index_with(image)
      link = File.join(@tmp, 'link')
      File.symlink(__FILE__, link)
      linked = avatar_zip(valid.except('user3.png'))
      Zip::File.open(linked.path) { |z| z.add('user3.png', link) }

      assert_no_difference("ContestUser.count") do
        {
          avatar_zip(valid.merge('user2.png' => 'x')) => "Avatar contains invalid image for user2",
          avatar_zip(valid.except('user2.png')) => "Avatar does not contain images for user2",
          linked => "Avatar does not contain images for user3",
          Rack::Test::UploadedFile.new(StringIO.new('x'), 'image/png', original_filename: 'a.png') => "Avatar is not an image or a valid zip file",
        }.each { |file, message| assert_equal [message], batch_create(avatar: file) }
        # the archive is valid but creating the users fails
        assert_equal ["Nickname is too long (maximum is 12 characters)"], batch_create(avatar: avatar_zip(valid), nickname_format: "longnickname%d")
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

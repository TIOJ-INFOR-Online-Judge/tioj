require "test_helper"
require "zip"
require "minitest/mock"

class TestdataControllerTest < ActionDispatch::IntegrationTest
  setup do
    @problem = problems(:one)
    @other = problems(:invisible)
    @tmp = Dir.mktmpdir
    @pre = SecureRandom.hex(6)
  end

  teardown do
    FileUtils.rm_rf(@tmp)
    FileUtils.rm_rf(Dir.glob(Rails.root.join('td', '*', "#{@pre}*")))
  end

  def upload(name, content)
    path = File.join(@tmp, @pre + name)
    File.write(path, content)
    Rack::Test::UploadedFile.new(path, 'text/plain')
  end

  def create_datum(problem)
    problem.testdata.create!(test_input: upload('a.in', 'x'), test_output: upload('a.out', 'y'))
  end

  def make_zip(files)
    path = File.join(@tmp, 'td.zip')
    Zip::File.open(path, create: true) { |z| files.each { |n, c| z.get_output_stream(@pre + n) { |f| f.write(c) } } }
    Rack::Test::UploadedFile.new(path, 'application/zip')
  end

  test "non-admin top-level show redirects" do
    sign_in users(:userOne)
    get testdatum_path(testdata(:one_1), type: 'input')
    assert_redirected_to root_path
  end

  test "non-admin problem testdata index redirects to problem" do
    sign_in users(:userOne)
    get problem_testdata_path(@problem)
    assert_redirected_to problem_path(@problem)
  end

  test "show under wrong problem is not found" do
    sign_in users(:adminOne)
    td = create_datum(@problem)
    get problem_testdatum_path(@other, td, type: 'input')
    assert_response :not_found
  end

  test "batch_create is all or nothing" do
    sign_in users(:adminOne)
    zip = make_zip('a.in' => 'x', 'a.out' => 'y', 'b.in' => 'x', 'b.out' => 'y')
    build = Testdatum.method(:new)
    count = 0
    fail_second = ->(*args, &blk) { build.(*args, &blk).tap { |td| td.time_limit = -1 if (count += 1) == 2 } }
    assert_no_difference -> { Testdatum.count } do
      Testdatum.stub(:new, fail_second) do
        post batch_new_problem_testdata_path(@problem), params: { testdatum: { testdata_file_list: zip, testdata_pairs: [['a.in', 'a.out'], ['b.in', 'b.out']].map { |x| x.map { |n| @pre + n } }.to_json, time_limit: 1000, vss_limit: 65536, output_limit: 65536 } }
      end
    end
    assert_match "Time limit must be greater than or equal to 0", response.body
    assert_empty Dir.glob("#{Rails.root}/td/#{@problem.id}/#{@pre}a.in-*")
  end

  test "batch_create json returns 422 for invalid zip" do
    sign_in users(:adminOne)
    bad_zip = upload('bad.zip', 'not a zip archive')
    post batch_new_problem_testdata_path(@problem, format: :json), params: {
      testdatum: {
        testdata_file_list: bad_zip,
        testdata_pairs: [['a.in', 'a.out']].to_json,
        time_limit: 1000, vss_limit: 65536, output_limit: 65536
      }
    }
    assert_response :unprocessable_entity
    assert_includes response.parsed_body["base"], "Invalid request"
  end

  test "batch_create json returns 422 for invalid testdata_pairs" do
    sign_in users(:adminOne)
    zip = make_zip('a.in' => 'x', 'a.out' => 'y')
    post batch_new_problem_testdata_path(@problem, format: :json), params: {
      testdatum: {
        testdata_file_list: zip,
        testdata_pairs: "invalid".to_json,
        time_limit: 1000, vss_limit: 65536, output_limit: 65536
      }
    }
    assert_response :unprocessable_entity
    assert_includes response.parsed_body["base"], "Invalid testdata pairs"
  end

  test "batch_create json returns 422 for validation errors" do
    sign_in users(:adminOne)
    zip = make_zip('a.in' => 'x', 'a.out' => 'y')
    post batch_new_problem_testdata_path(@problem, format: :json), params: {
      testdatum: {
        testdata_file_list: zip,
        testdata_pairs: [["#{@pre}a.in", "#{@pre}a.out"]].to_json,
        time_limit: -1, vss_limit: 65536, output_limit: 65536
      }
    }
    assert_response :unprocessable_entity
    assert_includes response.parsed_body["base"], "Time limit must be greater than or equal to 0"
  end

  test "batch_update delete removes files" do
    sign_in users(:adminOne)
    td = create_datum(@other)
    paths = [td.test_input.path, td.test_output.path]
    assert paths.all? { |p| File.exist?(p) }
    post batch_edit_problem_testdata_path(@other), params: { td: { td.id.to_s => { time_limit: 1000, position: 0, form_delete: '1' } } }
    assert_not Testdatum.exists?(td.id)
    assert paths.none? { |p| File.exist?(p) }
  end

  test "batch_update with missing td entry is rejected without changes" do
    sign_in users(:adminOne)
    a, b = create_datum(@other), create_datum(@other)
    before = Testdatum.where(id: [a.id, b.id]).order(:id).map(&:attributes)
    post batch_edit_problem_testdata_path(@other), params: { td: { a.id.to_s => { time_limit: 1, position: 5, form_delete: '1' } } }
    assert_redirected_to batch_edit_problem_testdata_path(@other)
    assert_equal before, Testdatum.where(id: [a.id, b.id]).order(:id).map(&:attributes)
  end
end

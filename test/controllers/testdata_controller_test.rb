require "test_helper"
require "minitest/mock"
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

  test "batch_update delete removes files" do
    sign_in users(:adminOne)
    td = create_datum(@other)
    paths = [td.test_input.path, td.test_output.path]
    assert paths.all? { |p| File.exist?(p) }
    post batch_edit_problem_testdata_path(@other), params: { td: { td.id.to_s => { time_limit: 1000, position: 0, form_delete: '1' } } }
    assert_not Testdatum.exists?(td.id)
    assert paths.none? { |p| File.exist?(p) }
  end

  test "batch_update deletes testdata without files" do
    sign_in users(:adminOne)
    rows = @problem.testdata.to_h { |td| [td.id.to_s, { form_delete: '1' }] }
    assert_changes -> { @problem.testdata.count }, to: 0 do
      post batch_edit_problem_testdata_path(@problem), params: { td: rows }
    end
    assert_redirected_to problem_testdata_path(@problem)
  end

  test "batch_update with missing td entry is rejected without changes" do
    sign_in users(:adminOne)
    a, b = create_datum(@other), create_datum(@other)
    before = Testdatum.where(id: [a.id, b.id]).order(:id).map(&:attributes)
    post batch_edit_problem_testdata_path(@other), params: { td: { a.id.to_s => { time_limit: 1, position: 5, form_delete: '1' } } }
    assert_redirected_to batch_edit_problem_testdata_path(@other)
    assert_equal before, Testdatum.where(id: [a.id, b.id]).order(:id).map(&:attributes)
  end

  def batch_create_testdata(file, pairs)
    sign_in users(:adminOne)
    post batch_new_problem_testdata_path(@problem), params: { testdatum: { testdata_file_list: file, testdata_pairs: pairs.to_json, time_limit: 1000, vss_limit: 65536, output_limit: 65536 } }
  end

  def make_raw_zip(&)
    path = File.join(@tmp, 'raw.zip')
    Zip::File.open(path, create: true, &)
    Rack::Test::UploadedFile.new(path, 'application/zip')
  end

  test "batch_create never touches files outside the archive" do
    files = { "#{@pre}small" => 'secret', "#{@pre}large" => '0' * TestdataController::COMPRESS_THRESHOLD }
    files.each { |n, c| File.write(File.join(@tmp, n), c) }
    names = files.keys.map { |n| "../#{File.basename(@tmp)}/#{n}" }
    zip = make_raw_zip { |z| names.each { |n| z.get_output_stream(n) { |f| f.write('x') } } }
    assert_no_difference -> { Testdatum.count } do
      batch_create_testdata(zip, [names])
    end
    assert_match 'Invalid file name in the archive', response.body
    files.each { |n, c| assert_equal c, File.read(File.join(@tmp, n)) }
  end

  test "batch_create rejects entries that are not plain files" do
    File.write(File.join(@tmp, 'target'), 'secret')
    File.symlink(File.join(@tmp, 'target'), File.join(@tmp, 'link'))
    work = File.join(@tmp, 'work')
    Dir.mkdir(work)
    zip = make_raw_zip do |z|
      z.get_output_stream('ok') { |f| f.write('x') }
      z.get_output_stream('.') { |f| f.write('x') }
      z.get_output_stream('..') { |f| f.write('x') }
      z.get_output_stream('dir/../file') { |f| f.write('x') }
      z.get_output_stream('dir/..') { |f| f.write('x') }
      z.get_output_stream('+file') { |f| f.write('x') }
      z.get_output_stream('') { |f| f.write('x') }
      z.mkdir('dir')
      z.add('link', File.join(@tmp, 'link'))
    end
    # rubyzip refuses to create absolute names
    File.binwrite(zip.path, File.binread(zip.path).gsub('+file', '/file'))
    tmpdir = ENV['TMPDIR']
    ENV['TMPDIR'] = work
    ['', '.', '..', 'dir/../file', 'dir/..', '/file', 'dir/', 'link'].each do |name|
      assert_no_difference -> { Testdatum.count } do
        batch_create_testdata(zip, [['ok', name]])
      end
      assert_match 'Invalid file name in the archive', response.body, name
    end
  ensure
    ENV['TMPDIR'] = tmpdir
  end

  test "batch_create accepts files in directories" do
    pairs = %w[1 2/3].map { |dir| %w[in out].map { |ext| "#{dir}/#{@pre}a.#{ext}" } }
    zip = make_raw_zip { |z| pairs.flatten.each { |n| z.get_output_stream(n) { |f| f.write(n) } } }
    assert_difference -> { @problem.testdata.count }, 2 do
      batch_create_testdata(zip, pairs)
    end
    saved = @problem.testdata.order(:id).last(2)
    assert_equal pairs, saved.map { |td| [td.test_input, td.test_output].map { |f| File.read(f.path) } }
    saved.each { |td| assert_match(/\A#{@pre}a\.in-\h{8}/, td.test_input_identifier) }
  end

  test "create and update reject strings instead of uploaded files" do
    sign_in users(:adminOne)
    td = create_datum(@problem)
    str = '0' * TestdataController::COMPRESS_THRESHOLD
    assert_no_difference -> { Testdatum.count } do
      post problem_testdata_path(@problem), params: { testdatum: { test_input: str, test_output: str, time_limit: 1000, vss_limit: 65536, output_limit: 65536 } }
    end
    assert_response :success
    assert_match ERB::Util.html_escape("Test input can't be blank"), response.body

    patch problem_testdatum_path(@problem, td), params: { testdatum: { test_input: str } }
    assert_response :success
    assert_equal 'x', File.read(td.reload.test_input.path)
  end

  test "update ignores problem_id param" do
    sign_in users(:adminOne)
    td = create_datum(@problem)
    [{ time_limit: 5 }, { time_limit: 6, test_input: upload('b.in', 'b'), test_output: upload('b.out', 'b') }].each do |params|
      patch problem_testdatum_path(@problem, td), params: { testdatum: { problem_id: @other.id, **params } }
      assert_redirected_to problem_testdata_path(@problem)
      assert_equal [@problem.id, params[:time_limit]], td.reload.values_at(:problem_id, :time_limit)
      assert File.exist?(td.test_input.path)
    end
  end

  test "downloads work for names that are encoded in URLs" do
    judge = JudgeServer.create!(name: "Valid", key: "testdata-controller-test-key")
    ['a+b', '測資'].each do |name|
      td = @problem.testdata.create!(test_input: upload("#{name}.in", 'input'), test_output: upload("#{name}.out", 'output'))
      sign_in users(:adminOne)
      { 'input' => 'in', 'output' => 'out' }.each do |type, ext|
        get testdatum_path(td, type: type)
        assert_response :success
        assert_equal type, response.body
        assert_includes URI.decode_uri_component(response.headers['Content-Disposition']), "filename*=UTF-8''#{@pre}#{name}.#{ext}"
      end
      get '/fetch/testdata', params: { key: judge.key, tid: td.id, input: 1 }
      assert_equal 'input', response.body
      get '/fetch/testdata', params: { key: judge.key, tid: td.id }
      assert_equal 'output', response.body
    end
  end

  test "batch_create accepts non-ASCII names" do
    zip = make_zip('測資1.in' => 'x', '測資1.out' => 'y')
    assert_difference -> { @problem.testdata.count } do
      batch_create_testdata(zip, [['測資1.in', '測資1.out'].map { |n| @pre + n }])
    end
    td = @problem.testdata.order(:id).last
    assert_equal ['x', 'y'], [td.test_input, td.test_output].map { |f| File.read(f.path) }
    assert_match(/\A#{@pre}測資1\.in-\h{8}/, td.test_input_identifier)
  end

  # Uploads of the block go to @tmp instead of td/.
  def with_temporary_testdata
    tmp = @tmp
    previous = %i[store_dir cache_dir].index_with { |name| TestdataUploader.instance_method(name) }
    previous.each_key { |name| TestdataUploader.define_method(name) { File.join(tmp, name.to_s) } }
    sign_in users(:adminOne)
    yield
  ensure
    previous.each { |name, method| TestdataUploader.define_method(name, method) }
  end

  def stored_files
    Dir.glob("#{@tmp}/{store_dir,cache_dir}/*")
  end

  test "batch_create blames the archive only for its own errors" do
    names = ["#{@pre}a", "#{@pre}a/b", "#{@pre}a/b/c", "#{'d' * 256}/a"]
    zip = make_raw_zip { |z| names.each { |n| z.get_output_stream(n) { |f| f.write('x') } } }
    names.permutation(2).each do |pair|
      assert_no_difference -> { Testdatum.count } do
        batch_create_testdata(zip, [pair])
      end
      assert_match 'Invalid request', response.body
    end
    Zip::File.stub(:open, ->(*) { raise Errno::ENOSPC }) do
      assert_raises(Errno::ENOSPC) { batch_create_testdata(zip, [names.first(2)]) }
    end
  end

  test "batch edit page lists testdata without files" do
    sign_in users(:adminOne)
    get batch_edit_problem_testdata_path(@problem)
    assert_response :success
    assert_select "input[name$='[time_limit]']", 2
  end

  test "invalid testdata leave no files behind" do
    with_temporary_testdata do
      td = create_datum(@problem)
      large = upload("large.in", "0" * TestdataController::COMPRESS_THRESHOLD)
      pairs = [["#{@pre}a.in", "#{@pre}a.out"]].to_json
      [
        [:post, problem_testdata_path(@problem), { test_input: large }], [:patch, problem_testdatum_path(@problem, td), { test_input: large }],
        [:post, batch_new_problem_testdata_path(@problem), { testdata_file_list: make_zip("a.in" => "x", "a.out" => "y"), testdata_pairs: pairs }],
      ].each do |verb, path, attributes|
        assert_no_changes -> { [Testdatum.order(:id).map(&:attributes), stored_files.sort] }, path do
          public_send(verb, path, params: { testdatum: { time_limit: -1, vss_limit: 65536, output_limit: 65536, **attributes } })
        end
        assert_response :success
        assert_includes css_select(".alert-danger li").map(&:text), "Time limit must be greater than or equal to 0"
      end
    end
  end

  test "downloading a testdatum without a file is not found" do
    %w[input output].each do |type|
      sign_in users(:adminOne)
      get testdatum_path(testdata(:one_1), type:)
      assert_response :not_found
    end
  end

  test "file names that are too long are refused" do
    with_temporary_testdata do
      td = create_datum(@problem)
      longest = "a" * (255 - 37 - @pre.size)
      limits = { time_limit: 1000, vss_limit: 65536, output_limit: 65536 }
      page = new_problem_testdatum_url(@problem)
      assert_no_changes -> { [Testdatum.order(:id).map(&:attributes), stored_files.sort] } do
        [[:post, problem_testdata_path(@problem)], [:patch, problem_testdatum_path(@problem, td)]].product(%i[test_input test_output]).each do |(verb, path), key|
          files = { test_input: upload("b.in", "x"), test_output: upload("b.out", "y"), key => upload("#{longest}a", "x") }
          public_send(verb, path, params: { testdatum: { **limits, **files } }, headers: { "Referer" => page })
          assert_denied page, "File name is too long."
        end
        ["", "dir/"].each do |dir|
          names = ["#{dir}#{@pre}#{longest}a", "a"]
          batch_create_testdata(make_raw_zip { |z| names.each { |n| z.get_output_stream(n) { |f| f.write("x") } } }, [names])
          assert_form_errors "Invalid file name in the archive"
        end
      end

      names = %w[in out].map { |dir| "#{dir}/#{@pre}#{longest}" }
      assert_difference -> { @problem.testdata.count } do
        batch_create_testdata(make_raw_zip { |z| names.each { |n| z.get_output_stream(n) { |f| f.write("x") } } }, [names])
      end

      patch problem_testdatum_path(@problem, td), params: { testdatum: { test_input: upload(longest, "z") } }
      assert_redirected_to problem_testdata_path(@problem)
      assert_equal "z", File.read(td.reload.test_input.path)
    end
  end
end

class TestdataController < ApplicationController
  before_action :authenticate_admin!
  before_action :set_problem, if: -> { params[:problem_id] }
  before_action :set_testdatum, only: [:show, :edit, :update, :destroy]
  before_action :set_testdata, only: [:batch_edit, :batch_update]
  before_action :check_filename_size, only: [:create, :update]
  helper_method :strip_uuid

  LIMITS = %i[time_limit vss_limit rss_limit output_limit]
  MAX_FILENAME_SIZE = 255 - '-'.size - SecureRandom.uuid.size
  COMPRESS_THRESHOLD = 128 * 1024
  TESTDATUM_LIMIT = 2 * 1024 * 1024 * 1024

  def index
    @testdata = @problem.testdata
  end

  def new
    @testdatum = @problem.testdata.build
  end

  def show
    type = params[:type]
    raise_not_found unless %w[input output].include?(type)
    file = @testdatum.public_send("test_#{type}")
    raise_not_found if file.blank?
    name = strip_uuid(@testdatum.public_send("test_#{type}_identifier"))
    name += '.zst' if @testdatum.public_send("#{type}_compressed?")
    send_file file.path, filename: name
  end

  def create
    @testdatum = @problem.testdata.build(compressed_td_params(testdatum_params))

    respond_to do |format|
      if @testdatum.save
        format.html { redirect_to problem_testdata_path(@problem), notice: 'Testdatum was successfully created.' }
        format.json { head :no_content }
      else
        format.html { render action: 'new' }
        format.json { render json: @testdatum.errors, status: :unprocessable_entity }
      end
    end
  end

  def batch_new
    @testdata_errors = ActiveModel::Errors.new(self)
  end

  def batch_create
    @testdata_errors = ActiveModel::Errors.new(self)
    attributes = batch_create_params
    begin
      Dir.mktmpdir do |tmp_folder|
        td_pair_dest = unzip_testdata(tmp_folder, attributes)
        Testdatum.transaction do
          td_pair_dest.each do |in_dest, out_dest|
            # generate testdata params
            testdatum_params = attributes.dup
            File.open(in_dest) do |in_file|
              File.open(out_dest) do |out_file|
                testdatum_params[:test_input] = in_file
                testdatum_params[:test_output] = out_file
                testdatum = @problem.testdata.build(compressed_td_params(testdatum_params))
                unless testdatum.save
                  testdatum.errors.full_messages.each do |msg|
                    @testdata_errors.add(:base, msg)
                  end
                end
              end
            end
          end
          raise ActiveRecord::Rollback unless @testdata_errors.empty?
        end
      end
    rescue ArgumentError => e
      @testdata_errors.add(:base, e.message)
      respond_to do |format|
        format.html { render action: 'batch_new' }
        format.json { render json: e.message, status: :unprocessable_entity }
      end
      return
    rescue StandardError
      # invalid zip file
      @testdata_errors.add(:base, 'Invalid request')
      respond_to do |format|
        format.html { render action: 'batch_new' }
        format.json { render json: message, status: :unprocessable_entity }
      end
      return
    end

    respond_to do |format|
      if @testdata_errors.empty?
        format.html { redirect_to problem_testdata_path(@problem), notice: 'Testdatum was successfully created.' }
        format.json { head :no_content }
      else
        format.html { render action: 'batch_new' }
        format.json { render json: testdata_errors, status: :unprocessable_entity }
      end
    end
  end

  def edit
  end

  def update
    respond_to do |format|
      if @testdatum.update(compressed_td_params(testdatum_params))
        format.html { redirect_to problem_testdata_path(@problem), notice: 'Testdatum was successfully updated.' }
        format.json { head :no_content }
      else
        format.html { render action: 'edit' }
        format.json { render json: @testdatum.errors, status: :unprocessable_entity }
      end
    end
  end

  def batch_edit
  end

  def batch_update
    rows = batch_update_params
    unless @testdata.all? { |td| rows[td.id.to_s] }
      return redirect_to batch_edit_problem_testdata_path(@problem), alert: 'Invalid request'
    end
    prev = {}

    params_arr = @testdata.map.with_index do |td, index|
      now = rows[td.id.to_s]
      cur = now.except(:form_same_as_above)
      if index == 0 or now[:form_same_as_above].to_i == 0
        prev = cur
      end
      prev[:form_delete] = cur[:form_delete]
      [td.id, prev.clone]
    end

    orig_order_mp = @testdata.map(&:id).map.with_index.to_h
    to_delete = params_arr.filter{|x| x[1][:form_delete].to_i != 0}.map{|x| x[0]}
    params_arr = params_arr.filter{|x| x[1][:form_delete].to_i == 0}.sort_by{|x|
      [x[1][:position].to_i, orig_order_mp[x[0]]]
    }.map.with_index{|x, index|
      x[1][:position] = index
      [x[0], x[1]]
    }.to_h

    paths = []
    begin
      Testdatum.acts_as_list_no_update do
        Testdatum.transaction do
          td_map = @testdata.index_by(&:id)
          params_arr.each do |id, x|
            td_map[id].update!(x)
          end
          paths = @testdata.select { |td| to_delete.include?(td.id) }.flat_map { |td| [td.test_input.path, td.test_output.path] }.compact
          Testdatum.where(id: to_delete).delete_all
        end
      end
      FileUtils.rm_f(paths)
      respond_to do |format|
        format.html { redirect_to problem_testdata_path(@problem), notice: 'Testdata was successfully updated.' }
        format.json { head :no_content }
      end
    rescue ActiveRecord::RecordInvalid => invalid
      respond_to do |format|
        format.html { render action: 'batch_edit' }
        format.json { render json: invalid.record.errors, status: :unprocessable_entity }
      end
    end
  end

  def destroy
    @testdatum.destroy
    respond_to do |format|
      format.html { redirect_to problem_testdata_path(@problem) }
      format.json { head :no_content }
    end
  end

  private
  def admin_denied_path
    params[:problem_id] ? problem_path(params[:problem_id]) : root_path
  end

  def set_testdatum
    @testdatum = (@problem ? @problem.testdata : Testdatum).find(params[:id])
  end

  def set_testdata
    @testdata = @problem.testdata
  end

  def set_problem
    @problem = Problem.find(params[:problem_id])
  end

  def check_filename_size
    files = testdatum_params.values_at(:test_input, :test_output).compact
    if files.any? { |file| file.original_filename.to_s.bytesize > MAX_FILENAME_SIZE }
      redirect_back_or_to root_path, alert: 'File name is too long.'
    end
  end

  def strip_uuid(x)
    x&.slice(0...-37)
  end

  def compress_file(f)
    Tempfile.create(binmode: true) do |tmpfile|
      File.open(f.path, 'rb') do |origfile|
        stream = Zstd::StreamingCompress.new(level: 7)
        while (buffer = origfile.read(1024 * 1024)) do
          tmpfile.write(stream.compress(buffer))
        end
        tmpfile.write(stream.finish)
      end
      tmpfile.flush
      nsize = tmpfile.size
      tmpfile.close
      if nsize < f.size
        File.rename tmpfile.path, f.path
        return true
      end
    end
    false
  end

  def compressed_td_params(params)
    if params[:test_input]
      params[:input_compressed] = false
      if params[:test_input].size >= COMPRESS_THRESHOLD
        params[:input_compressed] = compress_file(params[:test_input])
      end
    end
    if params[:test_output]
      params[:output_compressed] = false
      if params[:test_output].size >= COMPRESS_THRESHOLD
        params[:output_compressed] = compress_file(params[:test_output])
      end
    end
    params
  end

  # Never trust parameters from the scary internet, only allow the white list through.
  def batch_create_params
    params.expect(testdatum: [*LIMITS, :testdata_file_list, :testdata_pairs])
  end

  def valid_entry?(entry)
    entry.file? && entry.name != '' && entry.name.exclude?("\0") &&
      (entry.name.split('/', -1) & ['', '.', '..']).empty? && File.basename(entry.name).bytesize <= MAX_FILENAME_SIZE
  end

  def unzip_testdata(tmp_folder, checked_params)
    td_pairs = JSON.parse(checked_params[:testdata_pairs])
    unless td_pairs.is_a?(Array) and td_pairs.size <= 256 and td_pairs.all?{|x| x.is_a?(Array) and x.size == 2 and x.all?{|y| y.is_a?(String)}}
      raise ArgumentError.new("Invalid testdata pairs")
    end

    td_pair_dest = []
    Zip::File.open(checked_params[:testdata_file_list].path) do |zip|
      td_pairs.each do |infile, outfile|
        # check if the file exists (entry names are binary in rubyzip)
        in_entry = zip.find_entry(infile.b)
        out_entry = zip.find_entry(outfile.b)
        if in_entry.nil? or out_entry.nil?
          raise ArgumentError.new("File not found")
        end
        unless [in_entry, out_entry].all? { |entry| valid_entry?(entry) }
          raise ArgumentError.new("Invalid file name in the archive")
        end
        if in_entry.size + out_entry.size >= TESTDATUM_LIMIT
          raise ArgumentError.new("Individual testdata should not exceed 2 GiB")
        end
        td_pair_dest << [in_entry, out_entry].map do |entry|
          name = entry.name.dup.force_encoding(Encoding::UTF_8)
          entry.extract(name, destination_directory: tmp_folder, create_parent_directories: true)
          "#{tmp_folder}/#{name}"
        end
      end
    end

    checked_params.delete(:testdata_file_list)
    checked_params.delete(:testdata_pairs)
    td_pair_dest
  end

  def testdatum_params
    attributes = params.expect(testdatum: [:test_input, :test_output, *LIMITS])
    %i[test_input test_output].each do |key|
      next unless attributes.key?(key)
      attributes[key] = nil unless attributes[key].respond_to?(:path)
    end
    attributes
  end

  def batch_update_params
    return {} if @testdata.empty?
    fields = [*LIMITS, :position, :form_same_as_above, :form_delete]
    params.expect(td: @testdata.to_h { |td| [td.id.to_s, fields] })
  end
end

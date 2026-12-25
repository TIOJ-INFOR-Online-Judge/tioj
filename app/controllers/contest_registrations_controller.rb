class ContestRegistrationsController < InheritedResources::Base
  actions :index, :create, :update, :destroy
  before_action :authenticate_admin!
  before_action :set_registration, only: [:update, :destroy]
  before_action :set_contest_user, only: [:edit_contest_user, :update_contest_user]
  layout :set_contest_layout

  class CreateForm
    include ActiveModel::Model

    attr_accessor :num_start, :num_end, :username_format, :nickname_format, :password_length, :account_file, :avatar
    attr_accessor :account_table, :avatar_dir, :avatar_map

    validates_numericality_of :num_start, greater_than: 0, less_than_or_equal_to: 1024, if: ->{ !account_file }
    validates_numericality_of :num_end, greater_than: 0, less_than_or_equal_to: 1024, if: ->{ !account_file }
    validates_numericality_of :num_end, greater_than_or_equal_to: :num_start, if: ->{ !account_file && !errors.include?(:num_start) }
    validates_presence_of :username_format, if: ->{ !account_file }
    validates_presence_of :nickname_format, if: ->{ !account_file }
    validates_numericality_of :password_length, greater_than_or_equal_to: 4, less_than_or_equal_to: 32, if: ->{ !account_file }

    validates_each :username_format, :nickname_format do |record, attr, value|
      next if record.account_file || value.blank? || record.errors.include?(:num_start) || record.errors.include?(:num_end)
      begin
        # only allow widths and precisions below 100
        raise ArgumentError if !value.is_a?(String) || value.length > 32 || value.gsub('%%', '').match?(/%[^a-zA-Z%]*\d{3}/)
        range = record.num_start.to_i..record.num_end.to_i
        record.errors.add(attr, 'produces duplicate values') if range.map{|x| value % x}.uniq.size != range.size
      rescue ArgumentError
        record.errors.add(attr, 'is not a valid format string')
      end
    end

    validate :validate_and_generate_account_data
    validate :validate_avatar

    CHARSET = '23456789abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ'.chars
    def validate_and_generate_account_data
      if account_file
        begin
          content = account_file.read.force_encoding(Encoding::UTF_8)
          unless content.valid_encoding? && content.exclude?("\0")
            errors.add(:account_file, 'is not encoded in UTF-8')
            return
          end
          csv = CSV.parse(content.delete_prefix("\uFEFF"), headers: true, header_converters: :downcase)
        rescue
          errors.add(:account_file, 'is not a valid CSV file')
          return
        end
        unless (['username', 'nickname', 'password'] - csv.headers).empty?
          errors.add(:account_file, 'does not have the required columns')
          return
        end
        @account_table = csv.map {|x|
          [x['username'], x['nickname'], x['password']]
        }
        errors.add(:account_file, 'should contain 1 to 1024 users') unless (1..1024).cover?(@account_table.size)
      else
        return if errors.any?
        @account_table = (num_start.to_i..num_end.to_i).map {|x|
          [username_format % x, nickname_format % x, CHARSET.sample(password_length.to_i, random: SecureRandom).join]
        }
      end
    end

    def validate_avatar
      return unless avatar && @account_table
      unless avatar.is_a?(ActionDispatch::Http::UploadedFile)
        errors.add(:avatar, 'is not an uploaded file')
        return
      end
      if avatar.size > 32.megabytes
        errors.add(:avatar, 'should not exceed 32 MiB')
        return
      end
      return if valid_image?(avatar)
      # read as image failed; try zip
      tmpdir = Dir.mktmpdir
      begin
        users = @account_table.map {|x| x[0]}.to_set
        current_mp = {}
        Zip::File.open(avatar) do |zip_file|
          zip_file.each do |f|
            name = f.name.dup.force_encoding(Encoding::UTF_8)
            next unless f.file? && name.valid_encoding?
            basename = name[/\A([^\/\0]+)\.[[:alnum:]]+\z/, 1]
            next if basename.nil? || !users.include?(basename) || current_mp.include?(basename)
            f.extract(name, destination_directory: tmpdir)
            current_mp[basename] = name
            unless File.open(File.join(tmpdir, name)) {|image| valid_image?(image)}
              errors.add(:avatar, "contains invalid image for #{basename}")
              return
            end
          end
        end
        unless (users - current_mp.keys.to_set).empty?
          err_str = (users - current_mp.keys.to_set).join(', ')
          errors.add(:avatar, "does not contain images for #{err_str}")
          return
        end
        @avatar_dir = tmpdir
        @avatar_map = current_mp
      rescue Zip::Error
        errors.add(:avatar, 'is not an image or a valid zip file')
      ensure
        FileUtils.remove_dir(tmpdir) unless @avatar_dir
      end
    end

    def valid_image?(file)
      image = MiniMagick::Image.read(file)
      image.valid?
    ensure
      image&.destroy!
    end

    def save(contest)
      saved = false
      begin
        return false unless valid?
        ActiveRecord::Base.transaction do
          new_users = []
          @account_table.each do |x|
            user = ContestUser.new(
              contest: contest,
              username: x[0],
              nickname: x[1],
              password: x[2])
            if @avatar_dir
              File.open(File.join(@avatar_dir, @avatar_map[x[0]])) {|f| user.avatar = f}
            elsif avatar
              user.avatar = avatar
            else
              user.generate_random_avatar
            end
            unless user.save
              errors.merge!(user.errors)
              raise ActiveRecord::Rollback
            end
            new_users << user
          end
          registrations = new_users.map {|x| ContestRegistration.new(contest: contest, user: x, approved: true)}
          ContestRegistration.import(registrations)
          saved = true
        end
        return saved
      ensure
        FileUtils.remove_dir(@avatar_dir) if @avatar_dir
      end
    end
  end

  def batch_create
    @form = CreateForm.new(batch_create_params)
    if @form.save(@contest)
      @data_json = @form.account_table.map{|x| {username: x[0], nickname: x[1], password: x[2]}}.to_json
      @data_csv = CSV.generate do |csv|
        csv << ['Username', 'Nickname', 'Password']
        @form.account_table.each{|x| csv << x}
      end
      @data_csv = ERB::Util.url_encode(@data_csv)
      helpers.notify_contest_channel @contest.id
      flash.now[:notice] = 'Contest users were successfully created.'
      render 'batch_create_result'
    else
      render action: 'batch_new'
    end
  end

  def batch_new
    @form = CreateForm.new(num_start: 1, num_end: 10, password_length: 6)
  end

  def batch_op
    action = params[:action_type]
    if action == 'delete_contest_users'
      @contest.contest_users.destroy_all
      msg = 'Contest users were successfully deleted.'
    elsif action == 'unregister_all_users'
      approved_normal_registrations.where(team_id: nil).update_all(approved: false)
      msg = 'Users were successfully unregistered.'
    elsif action == 'unregister_all_teams'
      approved_normal_registrations.where.not(team_id: nil).update_all(approved: false)
      msg = 'Teams were successfully unregistered.'
    elsif action == 'approve_all'
      @contest.contest_registrations.where(approved: false).update_all(approved: true)
      msg = 'Registrations were successfully approved.'
    elsif action == 'delete_unapproved'
      @contest.contest_registrations.where(approved: false).delete_all
      msg = 'Registrations were successfully deleted.'
    else
      redirect_to contest_contest_registrations_path(@contest), alert: 'Invalid action.'
      return
    end
    helpers.notify_contest_channel @contest.id
    redirect_to contest_contest_registrations_path(@contest), notice: msg
  end

  def edit_contest_user
  end

  def update_contest_user
    if @user.update(contest_user_params)
      redirect_to contest_contest_registrations_path(@contest), notice: "Contest user was successfully updated."
    else
      respond_to do |format|
        format.html { render action: 'edit_contest_user' }
      end
    end
  end

  def create
    username = params[:username].to_s
    if cast_boolean(params[:use_regex])
      begin
        raise RegexpError if username.blank?
        pat = Regexp.new(username, timeout: 1)
        new_registrations = User.all.pluck(:id, :username).filter{|x| pat.match(x[1])}.map{|x|
          {user_id: x[0], contest_id: @contest.id, approved: true}
        }
      rescue RegexpError
        redirect_to contest_contest_registrations_path(@contest), alert: "Invalid regular expression."
        return
      end
      if new_registrations.empty?
        redirect_to contest_contest_registrations_path(@contest), alert: "User not found."
      else
        ContestRegistration.import(new_registrations, on_duplicate_key_update: [:approved])
        helpers.notify_contest_channel @contest.id
        redirect_to contest_contest_registrations_path(@contest), notice: "Users were successfully registered."
      end
    else
      @user = User.where(username: username).first
      if @user
        registered = begin
          @contest.contest_registrations.create(user: @user, approved: true).persisted?
        rescue ActiveRecord::RecordNotUnique
          false
        end
        if registered
          helpers.notify_contest_channel @contest.id
          redirect_to contest_contest_registrations_path(@contest), notice: "User was successfully registered."
        else
          redirect_to contest_contest_registrations_path(@contest), alert: "User already registered."
        end
      else
        redirect_to contest_contest_registrations_path(@contest), alert: "User not found."
      end
    end
  end

  def update
    approved = cast_boolean(params.expect(contest_registration: [:approved])[:approved])
    raise ActionController::BadRequest, 'invalid value: contest_registration[approved]' if approved.nil?
    @registration.update!(approved: approved)
    msg = approved ? 'Registration was successfully approved.' : 'User was successfully unregistered.'
    helpers.notify_contest_channel @contest.id
    redirect_to contest_contest_registrations_path(@contest), notice: msg
  end

  def destroy
    if @registration.user.type == 'ContestUser'
      @registration.user.destroy
      msg = 'Contest user was successfully deleted.'
    else
      @registration.destroy
      msg = 'Registration was successfully deleted.'
    end
    helpers.notify_contest_channel @contest.id
    redirect_to contest_contest_registrations_path(@contest), notice: msg
  end

  def index
    registrations = @contest.contest_registrations.includes(:user, :team)
    @duplicate_names = registrations.group_by{|x| x.user.username }.select{|k, v| v.size > 1 }.map(&:first).to_set

    @registered_teams = registrations.select{|x| x.approved && x.team.present?}.sort_by{|x| x.team_id.to_i} # make same team consecutive
    approved_users    = registrations.select{|x| x.approved && x.team.nil?}.group_by{|x| x.user.type}
    @contest_users    = approved_users['ContestUser']
    @registered_users = approved_users['User']
    @unapproved_users = registrations.select{|x| not x.approved}.sort_by{|x| x.team_id.to_i} # make same team consecutive
  end

 private

  def admin_denied_path
    contest_path(@contest)
  end

  def set_registration
    @registration = @contest.contest_registrations.find(params[:id])
  end

  def approved_normal_registrations
    @contest.contest_registrations.joins(:user).where(approved: true, user: {type: 'User'})
  end

  def set_contest_user
    @user = @contest.contest_users.find(params[:id])
  end

  def batch_create_params
    params.expect(contest_registrations_controller_create_form: [
      :num_start, :num_end, :username_format, :nickname_format, :password_length, :account_file, :avatar
    ])
  end

  def contest_user_params
    params.expect(contest_user: [:username, :nickname, :password, :password_confirmation])
  end
end

class ContestsController < ApplicationController
  before_action :authenticate_user_and_running_if_single_contest!, only: [:dashboard, :dashboard_update]
  before_action :authenticate_user!, only: [:register, :register_update]
  before_action :authenticate_admin!, only: [:set_contest_task, :new, :create, :edit, :update, :destroy]
  before_action :check_started!, only: [:dashboard, :dashboard_update]
  before_action :set_tasks, only: [:show, :dashboard, :dashboard_update, :set_contest_task]
  before_action :calculate_ranking, only: [:dashboard, :dashboard_update]
  before_action :set_team_and_registration, only: [:register, :register_update]
  layout :set_contest_layout, only: [:show, :edit, :register, :register_update, :dashboard, :sign_in]

  def set_contest_task
    name = Problem.visible_states.key(Integer(params[:alter_to], exception: false))
    if name.nil?
      redirect_to contest_path(@contest), alert: 'Invalid visibility state.'
      return
    end
    Problem.transaction do
      @tasks.each do |task|
        next if task.update(visible_state: name)
        redirect_to contest_path(@contest), alert: "Problem #{task.id} cannot be updated: #{task.errors.full_messages.join(', ')}."
        raise ActiveRecord::Rollback
      end
    end
    return if performed?
    redirect_to contest_path(@contest), notice: "Contest tasks set to #{helpers.visible_state_desc_map[name]}."
  end

  def calculate_ranking
    unless @contest.is_started?
      authenticate_admin!
    end

    self_only = false
    c_submissions = nil
    if not @contest.dashboard_during_contest and @contest.is_running?
      authenticate_user!
      if not current_user.admin?
        c_submissions = @contest.submissions.where("user_id = ?", current_user.id)
        flash.now[:notice] = "You can only see your own score."
        self_only = true
      else
        c_submissions = @contest.submissions
      end
    else
      c_submissions = @contest.submissions
    end
    c_submissions = c_submissions.includes(:submission_subtask_result) if @contest.type_ioi_new?

    freeze_start = (
        (current_user&.admin? && !params[:with_freeze]) || self_only ?
        @contest.end_time : @contest.freeze_after)
    if freeze_start != @contest.end_time and Time.now >= freeze_start
      flash.now[:notice] = "Scoreboard is now frozen."
    end

    user_team_mapping = @contest.contest_registrations.where(approved: true).where.not(team_id: nil).map{|x| [x.user_id, x.team_id]}.to_h
    @data = helpers.ranklist_data(
      c_submissions.order(:created_at),
      @contest.start_time, freeze_start, @contest.contest_type,
      user_team_mapping
    )
    @data[:participants] |= @contest.approved_registered_users.ids - user_team_mapping.keys
    @data[:teams] |= user_team_mapping.values
    participant_ids = @data[:participants].to_set
    all_users = UserBase.where(id: @contest.approved_registered_users.ids.to_set | participant_ids).all
    user_map = all_users.map { |u| [u.id, u] }.to_h
    @participants = all_users.select { |u| participant_ids.include?(u.id) }
    @teams = Team.where(id: @data[:teams])
    @team_users = user_team_mapping.group_by { |_, team_id| team_id }.transform_values { |pairs|
      pairs.map { |user_id, _| user_map[user_id] }
    }
    @data[:tasks] = @tasks.map(&:id)
    @data[:contest_type] = @contest.contest_type

    current_team = user_team_mapping[current_user&.id]
    if current_user.nil?
      @data[:user_id] = nil
    elsif current_team.nil?
      @data[:user_id] = "user_#{current_user.id}"
    else
      @data[:user_id] = "team_#{current_team}"
    end

    @data[:timestamps] = {
      start: helpers.to_us(@contest.start_time),
      end: helpers.to_us(@contest.end_time),
      freeze: helpers.to_us(@contest.freeze_after),
      current: helpers.to_us(Time.now.clamp(@contest.start_time, @contest.end_time)),
    }
  end

  def dashboard
  end

  def dashboard_update
    respond_to do |prefix|
      prefix.js
    end
  end

  def index
    @contests = Contest.order(id: :desc).page(page_number)
    @registrations = @contests.map { |contest| contest.find_registration(current_user) }.compact
    @registrations = @registrations.map{|x| [x.contest_id, x.approved]}.to_h
  end

  def show
    @registration = @contest.find_registration(current_user)
  end

  def new
    @contest = Contest.new
    1.times { @contest.contest_problem_joints.build }
    @ban_compiler_ids = Set[]
  end

  def edit
    @ban_compiler_ids = @contest.compilers.map(&:id).to_set
  end

  def create
    @contest = Contest.new
    saved = save_contest
    return if performed?
    respond_to do |format|
      if saved
        format.html { redirect_to @contest, notice: 'Contest was successfully created.' }
        format.json { render action: 'show', status: :created, location: @contest }
      else
        format.html { render action: 'new' }
        format.json { render json: @contest.errors, status: :unprocessable_entity }
      end
    end
  end

  def update
    saved = save_contest
    return if performed?
    if saved
      if @contest.saved_change_to_register_mode&.first == 'require_approval'
        @contest.contest_registrations.update_all(approved: true)
      end
      helpers.notify_contest_channel @contest.id
    end
    respond_to do |format|
      if saved
        format.html { redirect_to @contest, notice: 'Contest was successfully updated.' }
        format.json { head :no_content }
      else
        format.html { render action: 'edit' }
        format.json { render json: @contest.errors, status: :unprocessable_entity }
      end
    end
  end

  def destroy
    @contest.destroy
    respond_to do |format|
      format.html { redirect_to contests_url }
      format.json { head :no_content }
    end
  end

  def register
  end

  def register_update
    unless @contest.can_register?
      flash[:alert] = 'Registration is closed.'
      redirect_to @contest
      return
    end
    user_id = current_user.id
    team_id = params[:team_id].to_s.presence&.to_i
    cancel = cast_boolean(params[:cancel])
    if team_id && !cancel
      if not @contest.allow_team_register? then
        flash[:alert] = 'Register as team is not allowed in this contest.'
        redirect_to @contest
        return
      end

      if not current_user.teams.exists?(team_id) then
        flash[:alert] = 'Cannot register as this team.'
        redirect_to @contest
        return
      end
    end

    # lock for team size check
    ContestRegistration.with_advisory_lock("#{@contest.id}") do
      if cancel
        destroyed = @contest.contest_registrations.where(user_id: user_id, team_id: team_id).destroy_all
        respond_to do |format|
          if destroyed.empty?
            format.html { redirect_to @contest, alert: 'No matching registration to cancel.' }
            format.json { head :unprocessable_entity }
          else
            format.html { redirect_to @contest, notice: 'Successfully unregistered.' }
            format.json { head :no_content }
          end
        end
      else
        entry = @contest.contest_registrations.new(user_id: user_id, team_id: team_id, approved: !@contest.require_approval?)
        begin
          saved = entry.save
        rescue ActiveRecord::RecordNotUnique
          entry.errors.add(:user, :taken)
        end
        respond_to do |format|
          if saved
            format.html { redirect_to @contest, notice: @contest.require_approval? ? 'Registration request sent. Approval is pending.' : 'Successfully registered.' }
            format.json { head :no_content }
          else
            @registration = entry
            format.html { render action: 'register', location: @contest }
            format.json { render json: entry.errors, status: :unprocessable_entity }
          end
        end
      end
    end
  end

  ## Single Contest

  def sign_in_post
    sign_in_params = params.expect(user: [:username, :password])
    order_clause = UserBase.arel_table[:type].eq('ContestUser').desc # ORDER BY (type='ContestUser') DESC
    user = @contest.approved_registered_users.where(username: sign_in_params[:username]).order(order_clause).first
    if user && user.valid_password?(sign_in_params[:password])
      session[:single_contest] ||= {}
      session[:single_contest][@contest.id] ||= {}
      session[:single_contest][@contest.id][:user_id] = user.id
      url = session.dig(:single_contest, @contest.id, :previous_url)
      url = single_contest_path(@contest) unless url
      redirect_to url, notice: "Signed in successfully."
    else
      flash[:alert] = "Invalid login or password."
      render 'single_contest/sign_in', layout: 'single_contest'
    end
  end

  def sign_in
    render 'single_contest/sign_in'
  end

  def sign_out
    session[:single_contest]&.delete(@contest.id)
    redirect_to single_contest_path(@contest), notice: "Signed out successfully."
  end

 private

  def set_tasks
    @tasks = @contest.contest_problem_joints.order("id ASC").includes(:problem).map{|e| e.problem}
  end

  def set_team_and_registration
    @teams = current_user.teams
    @registration = @contest.find_registration(current_user)
    team = @registration&.team
    if team.present?
      @teammate_registrations = @contest.contest_registrations
                                  .where(team: team)
                                  .includes(:user)
                                  .map { |reg| [reg.user, reg] }
    end
  end

  def nested_rows(rows)
    rows.is_a?(Array) ? rows : rows.values
  end

  def save_contest
    attributes = contest_params
    @ban_compiler_ids = ban_compiler_ids(@contest, attributes)
    attributes[:compiler_ids] = @ban_compiler_ids.to_a if attributes.key?(:compiler_ids)
    @contest.with_lock do
      joints = @contest.contest_problem_joints.load
      begin
        @contest.assign_attributes(attributes)
      rescue ActiveRecord::RecordNotFound
        redirect_back_or_to root_path, alert: 'Invalid compiler or task.'
        raise ActiveRecord::Rollback
      end
      # The unique index does not allow swapping problems row by row.
      joints.where(id: joints.filter_map { |joint| joint.id if joint.problem_id_changed? }).update_all(problem_id: nil)
      tasks_valid?(attributes) && @contest.save or raise ActiveRecord::Rollback
    end
  end

  def tasks_valid?(attributes)
    rows = nested_rows(attributes[:contest_problem_joints_attributes] || [])
    tasks = @contest.contest_problem_joints.reject(&:marked_for_destruction?).map(&:problem_id)
    if rows.any? { |row| invalid_task?(row) }
      @contest.errors.add(:problems, 'contain an invalid ID')
    elsif tasks.uniq.size != tasks.size
      @contest.errors.add(:problems, 'contain duplicates')
    elsif (missing = tasks - Problem.where(id: tasks).ids).any?
      @contest.errors.add(:problems, "do not exist: #{missing.join(', ')}")
    end
    @contest.errors.empty?
  end

  def invalid_task?(row)
    return false if cast_boolean(row[:_destroy]) || row[:id].present? && !row.key?(:problem_id)
    Integer(row[:problem_id], exception: false).nil?
  end

  def check_started!
    unless @contest.is_started? || current_user&.admin?
      flash[:notice] = 'Contest has not yet started.'
      redirect_to @contest
      return
    end
  end

  # Never trust parameters from the scary internet, only allow the white list through.
  def contest_params
    attributes = params.expect(contest: [
      :title,
      :description,
      :description_before_contest,
      :start_time,
      :end_time,
      :register_before,
      :register_mode,
      :contest_type,
      :cd_time,
      :cd_per_problem,
      :disable_discussion,
      :allow_qa_before_start,
      :freeze_minutes,
      :dashboard_during_contest,
      :show_detail_result,
      :hide_old_submission,
      :skip_group,
      :default_single_contest,
      :max_team_size,
      compiler_ids: [],
      contest_problem_joints_attributes: [[
        :id,
        :problem_id,
        :_destroy
      ]]
    ])
    %i[start_time end_time register_before].each do |key|
      raise ActionController::BadRequest, "invalid value: #{key}" unless attributes[key].nil? || attributes[key].is_a?(String)
    end
    attributes
  end
end

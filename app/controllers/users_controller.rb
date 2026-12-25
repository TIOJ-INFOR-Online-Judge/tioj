class UsersController < ApplicationController
  before_action :authenticate_current!, only: [:changed_problems, :changed_submissions]
  before_action :set_user, only: [:show, :changed_problems, :changed_submissions]

  def index
    @users = Kaminari.paginate_array(get_sorted_user).page(page_number).per(25)
  end

  def show
    @problems = Problem.listed(include_hidden: current_user&.admin?).select(:id).order(id: :asc)
    tried = @user.submissions.where(contest_id: nil, problem_id: @problems).distinct
    ac = tried.where(result: 'AC')
    @tried = tried.pluck(:problem_id).index_with(2).merge(ac.pluck(:problem_id).index_with(1))
  end

  def changed_problems
    ac_cur = @user.submissions.select(:problem_id).where(result: 'AC', contest_id: nil).group(:problem_id).map(&:problem_id)
    ac_old = @user.submissions.joins(:old_submission).select(:problem_id).where(old_submission: {result: 'AC'}).group(:problem_id).map(&:problem_id)
    changed = ac_old - ac_cur
    @problems = Problem.listed(include_hidden: current_user.admin?).where(id: changed)
    @problems = @problems.order(id: :asc).page(page_number).per(50)
  end

  def changed_submissions
    if current_user&.admin? and params[:all_user] == '1'
      @submissions = Submission
    else
      @submissions = @user.submissions
    end
    @submissions = @submissions.includes(:old_submission).where(old_submission: {result: 'AC'}).where.not(result: 'AC')
    if not params[:problem_id].blank?
      @problem = Problem.find(params[:problem_id].to_s)
      @submissions = @submissions.where(problem_id: @problem.id)
    end
    filter_status = normalize_filter_values(params[:filter_status])
    @submissions = @submissions.where(result: filter_status & @verdict.keys) if filter_status.present?
    @submissions = @submissions.order(id: :desc).page(page_number).preload(:user, :compiler, :problem)
  end

  def current
    authenticate_user!
    redirect_to user_path(current_user) + '/' + URI::RFC2396_PARSER.escape(params[:path])
  end

  private

  def authenticate_current!
    unless current_user&.admin? or current_user&.username == params[:id]
      flash[:alert] = 'Insufficient User Permissions.'
      redirect_to action: 'index'
      return
    end
  end

  def set_user
    begin
      @user = User.friendly.find(params[:id])
      if @user.blank?
        redirect_to users_path, alert: "Username '#{params[:id]}' not found."
        return
      end
    rescue ActiveRecord::RecordNotFound => e
      redirect_to users_path, alert: "Username '#{params[:id]}' not found."
      return
    end
  end
end

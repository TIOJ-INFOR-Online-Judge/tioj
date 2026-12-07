class AnnouncementsController < InheritedResources::Base
  actions :index, :create, :edit, :update, :destroy # no :show & :new
  before_action :authenticate_admin!
  before_action :set_announcement, only: [:edit, :update, :destroy]
  before_action :redirect_contest, only: [:edit]
  before_action :set_paths, only: [:create, :update, :destroy]
  layout :set_contest_layout, only: [:index, :create, :edit, :update]

  def index
    @announcements = @annos
    @announcement = Announcement.new
  end

  def create
    if @contest
      @announcement = @contest.announcements.build(announcement_params)
    end
    create! do |success, failure|
      success.html { redirect_to @page_path }
      failure.html do
        @announcements = @annos
        render :index
      end
    end
  end

  def update
    update! { @page_path }
  end

  def destroy
    destroy! { @page_path }
  end

  private

  def set_announcement
    @announcement = Announcement.find(params[:id])
    raise_not_found if @contest && @contest.id != @announcement.contest_id
    @contest ||= @announcement.contest
  end

  def redirect_contest
    if @layout != :contest and @announcement.contest_id
      redirect_to URI::join(contest_url(@contest) + '/', request.fullpath[1..]).to_s
    end
  end

  def set_paths
    if @contest
      @page_path = contest_announcements_path(@contest)
    else
      @page_path = announcements_path
    end
  end

  def admin_denied_path
    root_path
  end

  def announcement_params
    params.require(:announcement).permit(:title, :body)
  end

end

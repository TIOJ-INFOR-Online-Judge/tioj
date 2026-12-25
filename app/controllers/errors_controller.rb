class ErrorsController < ApplicationController
  skip_before_action :set_layout_and_contest, :store_location, :set_anno

  MESSAGES = {
    404 => 'This page does not exist.',
    500 => 'An unexpected error has occurred. We have received the error report and will be addressing it promptly.',
  }

  def show
    status = params[:status].to_i
    @message = MESSAGES[status] || Rack::Utils::HTTP_STATUS_CODES[status]
    return render json: {message: @message} if request.format.json?
    render formats: :html, status:
  end
end

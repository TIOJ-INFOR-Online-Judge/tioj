class FetchController < ApplicationController
  skip_before_action :verify_authenticity_token
  before_action :authenticate_key
  layout false

  def testdata
    @testdata = Testdatum.find(params[:tid])
    if params[:input]
      @path = @testdata.test_input
    else
      @path = @testdata.test_output
    end
    send_file(@path.to_s)
  end

private
  def authenticate_key
    @judge = JudgeServer.authenticate(params[:key], request.remote_ip)
    head :unauthorized unless @judge
  end
end

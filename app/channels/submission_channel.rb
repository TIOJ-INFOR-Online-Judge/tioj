class SubmissionChannel < ApplicationCable::Channel
  def subscribed
    # reject() will return true
    if params[:id].is_a? Integer
      submission = Submission.find_by_id(params[:id])
      reject && return unless submission
      reject && return if single_contest && submission.contest_id != single_contest.id
      reject && return unless submission.allowed_for(current_user, effective_admin?)
      with_detail = submission.tasks_allowed_for(current_user, effective_admin?)
      stream_from "submission_#{submission.id}_subtasks"
      full = with_detail && (effective_admin? || (current_user && current_user.id == submission.user_id))
      stream_from "submission_#{submission.id}_testdata#{full ? '_full' : ''}" if with_detail
      stream_from "submission_#{submission.id}_overall#{effective_admin? ? '' : '_nojce'}"
      init_data(submission, with_detail: with_detail, with_jce: effective_admin?, full: full)
    else
      reject && return unless params[:id].is_a?(Array) && params[:id].all?(Integer)
      reject && return if params[:id].size > 20
      submissions = Submission.includes(:problem, :contest).where(id: params[:id])
      submissions = submissions.where(contest_id: single_contest.id) if single_contest
      submissions = submissions.filter{|s| s.allowed_for(current_user, effective_admin?)}
      reject && return if submissions.empty?
      submissions.each do |s|
        stream_from "submission_#{s.id}_overall_nojce"
        init_data(s, overall_only: true)
      end
    end
  end

  def unsubscribed
  end

  def self.broadcast_testdata(submission_id, results, full)
    results = results.map{|t| t.except(:message_type, :message)} unless full
    ActionCable.server.broadcast("submission_#{submission_id}_testdata#{full ? '_full' : ''}", {testdata: results})
  end

  private

  def init_data(submission, with_detail: false, with_jce: false, full: false, overall_only: false)
    unless overall_only
      transmit({subtask_scores: submission.get_subtask_result})
      if with_detail
        attrs = [:position, :result, :time, :rss, :vss, :score]
        attrs += [:message_type, :message] if full
        results = submission.submission_testdata_results.map { |t|
          attrs.to_h { |attr| [attr, t.read_attribute(attr)] }
        }
        transmit({testdata: results})
      end
    end
    msg = [:id, :score, :result, :total_time, :total_memory].map{|attr|
      [attr, submission.read_attribute(attr)]
    }.to_h
    msg[:message] = submission.read_attribute(:message) if with_jce or submission.result != 'JCE'
    transmit(msg)
  end
end

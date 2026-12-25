class SubmissionChannel < ApplicationCable::Channel
  def subscribed
    # reject() will return true
    if params[:id].is_a? Integer
      submission = Submission.find_by_id(params[:id])
      reject && return if single_contest && submission&.contest_id != single_contest.id
      reject && return unless submission&.allowed_for(current_user, effective_admin?)
      with_detail = submission&.tasks_allowed_for(current_user, effective_admin?)
      stream_from "submission_#{submission.id}_subtasks"
      full = with_detail && (effective_admin? || (current_user && current_user.id == submission.user_id))
      stream_from "submission_#{submission.id}_testdata#{full ? '_full' : ''}" if with_detail
      overall = overall_suffix(submission)
      stream_from "submission_#{submission.id}_overall#{overall}"
      init_data(submission, overall, with_detail: with_detail, full: full)
    else
      reject && return unless params[:id].is_a?(Array) && params[:id].size <= 20 && params[:id].all?(Integer)
      submissions = Submission.where(id: params[:id])
      submissions = submissions.where(contest_id: single_contest.id) if single_contest
      submissions = submissions.filter{|s| s.allowed_for(current_user, effective_admin?)}
      reject && return if submissions.empty?
      submissions.each do |s|
        stream_from "submission_#{s.id}_overall_public"
        init_data(s, '_public', overall_only: true)
      end
    end
  end

  def unsubscribed
  end

  def self.broadcast_testdata(submission_id, results, full)
    results = results.map{|t| t.except(:message_type, :message)} unless full
    ActionCable.server.broadcast("submission_#{submission_id}_testdata#{full ? '_full' : ''}", {testdata: results})
  end

  def self.broadcast_overall(submission_id, msg, suffixes = ['', '_nojce', '_public'])
    suffixes.each do |suffix|
      hide_message = suffix == '_public' || (suffix == '_nojce' && msg[:result] == 'JCE')
      ActionCable.server.broadcast("submission_#{submission_id}_overall#{suffix}", hide_message ? msg.except(:message) : msg)
    end
  end

  private

  def overall_suffix(submission)
    return '' if effective_admin?
    ApplicationController.helpers.user_can_view?(current_user, submission, submission.contest) ? '_nojce' : '_public'
  end

  def init_data(submission, overall, with_detail: false, full: false, overall_only: false)
    unless overall_only
      ActionCable.server.broadcast("submission_#{submission.id}_subtasks", {subtask_scores: submission.get_subtask_result})
      self.class.broadcast_testdata(submission.id, submission.submission_testdata_results.map{|t|
        [:position, :result, :time, :rss, :vss, :score, :message_type, :message].map{|attr|
          [attr, t.read_attribute(attr)]
        }.to_h
      }, full) if with_detail
    end
    msg = [:id, :score, :result, :total_time, :total_memory, :message].map{|attr|
      [attr, submission.read_attribute(attr)]
    }.to_h
    self.class.broadcast_overall(submission.id, msg, [overall])
  end
end

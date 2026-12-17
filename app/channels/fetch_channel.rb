class FetchChannel < ApplicationCable::Channel
  def subscribed
    return reject unless judge_server

    stream_from "fetch_#{judge_server.id}"
    stream_from 'fetch'
  end

  def td_result(data)
    return unless authorized_judge_server?

    data = data.deep_symbolize_keys
    submission = Submission.find(data[:submission_id])
    update_td_results(data[:results], submission)
  end

  def submission_result(data)
    return unless authorized_judge_server?

    data = data.deep_symbolize_keys
    submission = Submission.find(data[:submission_id])
    if ['Validating', 'waiting', 'queued'].include? data[:verdict]
      submission.update(result: data[:verdict])
      broadcast_overall(submission, {id: submission.id, result: data[:verdict]})
      return
    end
    update_td_results(data[:td_results], submission) if data[:td_results]
    update_hash = {}
    if data[:message]
      update_hash[:message] = data[:message]
    end
    update_hash[:result] = ApplicationController.judge_verdict.include?(data[:verdict]) ? data[:verdict] : 'JE'
    if submission.problem.summary_custom?
      update_hash[:score] = int_to_score(data[:score])
      update_hash[:total_time] = (BigDecimal(data[:total_time]) / 1000).round(0)
      update_hash[:total_memory] = data[:total_memory]
    elsif ['JE', 'JCE', 'CE', 'CLE'].include? update_hash[:result]
      update_hash[:score] = 0
      update_hash[:total_time] = 0
      update_hash[:total_memory] = 0
    else
      tds = submission.submission_testdata_results
      update_hash[:total_time] = tds.map{|i| i.time}.sum.round(0)
      update_hash[:total_memory] = tds.map{|i| i.rss}.max || 0
    end
    Submission.with_advisory_lock("#{submission.id}") do
      submission.update(**update_hash)
    end
    broadcast_overall(submission, update_hash.merge({id: submission.id}))
    notify_contest_channel(submission.contest_id, submission.user_id)
  end

  def report_queued(data)
    return unless authorized_judge_server?

    data = data.deep_symbolize_keys
    # judge client will report every 10 seconds if has submission queued; 30 seconds otherwise
    Submission.where(id: data[:submission_ids]).update_all(updated_at: Time.now)
    # requeue dead submissions
    Submission.where(result: ["received", "queued", "Validating"], updated_at: ..40.second.ago).update_all(result: "waiting")
  end

  def fetch_submission(data)
    return unless authorized_judge_server?

    n_retry = 5
    for i in 1..n_retry
      submission = Submission.where(result: "waiting").order(priority: :desc, id: :asc).first
      flag = false
      if submission
        Submission.with_advisory_lock("#{submission.id}") do
          submission = Submission.find_by(id: submission.id)
          if submission.nil? || submission.result != "waiting"
            if i != n_retry
              flag = true
              next # breaks with_lock
            end
            return
          end
          submission.update(result: "received")
        end
        next if flag
      else
        return
      end
      break
    end
    problem = submission.problem
    user = submission.user
    td_count = problem.testdata.count
    verdict_ignore_set = NumberListStr.to_arr(problem.verdict_ignore_td_list, td_count)
    priority = submission.priority * (2 ** 32) - submission.id
    data = {
      submission_id: submission.id,
      contest_id: submission.contest_id || -1,
      priority: priority,
      compiler: submission.compiler.name,
      time: submission.created_at_usec,
      code_base64: Base64.strict_encode64(submission.code_content.code),
      skip_group: problem.skip_group || submission.contest&.skip_group || false,
      user: {
        id: user.id,
        name: user.username,
        nickname: user.nickname,
      },
      problem: {
        id: problem.id,
        specjudge_type: Problem.specjudge_types[problem.specjudge_type],
        specjudge_compiler: problem.specjudge_compiler&.name,
        specjudge_compile_args: problem.specjudge_compile_args || "",
        sjcode: problem.sjcode || "",
        summary_type: Problem.summary_types[problem.summary_type],
        summary_compiler: problem.summary_compiler&.name,
        summary_code: problem.summary_code || "",
        interlib_type: Problem.interlib_types[problem.interlib_type],
        interlib: problem.interlib || "",
        interlib_impl: problem.interlib_impl || "",
        strict_mode: problem.strict_mode,
        num_stages: problem.num_stages,
        problem_prog_stages: problem.problem_prog_stage_arr,
        problem_prog_compiler: problem.problem_prog_compiler&.name,
        problem_prog_code: problem.problem_prog_code || "",
        judge_between_stages: problem.judge_between_stages,
        judge_abnormally_terminated: problem.judge_abnormally_terminated,
        judge_re_as_wa: problem.judge_re_as_wa,
        default_scoring_args: ApplicationController.shellsplit_safe(problem.default_scoring_args),
      },
      td: problem.testdata.map.with_index { |t, index|
        {
          id: t.id,
          updated_at: t.timestamp,
          time: t.time_limit * 1000, # us
          vss: t.vss_limit || 0,
          rss: t.rss_limit || 0,
          input_compressed: t.input_compressed,
          output_compressed: t.output_compressed,
          output: t.output_limit,
          verdict_ignore: verdict_ignore_set.include?(index),
        }
      },
      tasks: problem.subtasks.map { |s|
        {
          positions: s.td_list_arr(td_count),
          score: (s.score * BigDecimal('1e+6')).to_i,
        }
      },
    }
    ActionCable.server.broadcast("fetch_#{judge_server.id}", {type: 'submission', data: data})
    broadcast_overall(submission, {result: 'received', id: submission.id})
  end

  def unsubscribed
  end

  private

  # A failed subscription callback can leave an Action Cable channel object in the
  # connection's subscription map, so each privileged RPC also verifies the
  # connection identity before changing state.
  def authorized_judge_server?
    return true if judge_server

    reject
    false
  end

  def int_to_score(x)
    (x / BigDecimal('1e+6')).round(6).clamp(BigDecimal('-1e+6'), BigDecimal('1e+6'))
  end

  def update_td_results(data, submission)
    results = data.map { |res|
      {
        submission_id: submission.id,
        position: res[:position],
        result: res[:verdict],
        time: BigDecimal(res[:time]) / 1000,
        rss: res[:rss],
        vss: res[:vss],
        score: int_to_score(res[:score]),
        message_type: res[:message_type],
        message: res[:message],
      }
    }
    subtask_scores = nil
    update_hash = nil
    SubmissionTestdataResult.import(results, on_duplicate_key_update: [:result, :time, :vss, :rss, :score, :message_type, :message])
    return if not ['Validating', 'received', 'queued'].include?(submission.result)
    if submission.problem.summary_none?
      subtask_scores = submission.calc_subtask_result
      score = subtask_scores.sum{|x| x[:score]}
      max_score = BigDecimal('1e+12')
      score = score.clamp(-max_score, max_score).round(6)
      update_hash = {score: score}
    else
      update_hash = {}
    end
    Submission.with_advisory_lock("#{submission.id}") do
      submission.update_self_with_subtask_result(update_hash, subtask_scores)
    end
    ActionCable.server.broadcast("submission_#{submission.id}_subtasks", {subtask_scores: subtask_scores}) if subtask_scores
    [true, false].each{|full| SubmissionChannel.broadcast_testdata(submission.id, results, full)}
    broadcast_overall(submission, update_hash.merge({result: submission.result, id: submission.id}))
  end

  def broadcast_overall(submission, msg)
    msg_nojce = msg[:result] == 'JCE' ? msg.except(:message) : msg
    ActionCable.server.broadcast("submission_#{submission.id}_overall", msg)
    ActionCable.server.broadcast("submission_#{submission.id}_overall_nojce", msg_nojce)
  end
end

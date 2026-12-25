require "test_helper"

class SubmissionChannelTest < ActionCable::Channel::TestCase
  setup do
    stub_connection current_user: nil, single_contest: nil
    @public_submission = submissions(:ac)
    @hidden_submission = submissions(:invisible)
    [@public_submission, @hidden_submission].each do |submission|
      submission.create_submission_subtask_result!(result: [])
    end
  end

  test "anonymous visitor cannot subscribe to a hidden problem submission" do
    subscribe id: @hidden_submission.id
    assert_rejected_without_data(@hidden_submission)
  end

  test "ordinary user cannot subscribe to a hidden problem submission" do
    stub_connection current_user: users(:userOne), single_contest: nil
    subscribe id: @hidden_submission.id
    assert_rejected_without_data(@hidden_submission)
  end

  test "anonymous visitor can subscribe to a public problem submission" do
    subscribe id: @public_submission.id
    assert subscription.confirmed?
    assert_has_stream "submission_#{@public_submission.id}_overall_public"
    assert_equal 1, broadcasts("submission_#{@public_submission.id}_overall_public").size
  end

  test "admin can subscribe to a hidden problem submission" do
    stub_connection current_user: users(:adminOne), single_contest: nil
    subscribe id: @hidden_submission.id
    assert subscription.confirmed?
    assert_has_stream "submission_#{@hidden_submission.id}_overall"
  end

  test "batch subscription excludes hidden submissions" do
    subscribe id: [@public_submission.id, @hidden_submission.id]
    assert subscription.confirmed?
    assert_equal ["submission_#{@public_submission.id}_overall_public"], subscription.streams
    assert_empty broadcasts("submission_#{@hidden_submission.id}_overall_public")
  end

  test "batch subscription with only hidden submissions is rejected" do
    subscribe id: [@hidden_submission.id]
    assert_rejected_without_data(@hidden_submission)
  end

  test "contest-only problem cannot be accessed through a non-contest submission" do
    @public_submission.problem.update!(visible_state: :contest)
    subscribe id: @public_submission.id
    assert_rejected_without_data(@public_submission)
  end

  test "contest-only problem cannot be accessed before contest starts even by its submitter" do
    @public_submission.problem.update!(visible_state: :contest)
    @public_submission.update!(contest: contests(:two))
    stub_connection current_user: @public_submission.user, single_contest: nil
    subscribe id: @public_submission.id
    assert_rejected_without_data(@public_submission)
  end

  test "contest-only problem is accessible to its submitter after contest starts" do
    @public_submission.problem.update!(visible_state: :contest)
    @public_submission.update!(contest: contests(:four))
    stub_connection current_user: @public_submission.user, single_contest: nil
    subscribe id: @public_submission.id
    assert subscription.confirmed?
    assert_has_stream "submission_#{@public_submission.id}_overall_nojce"
  end

  test "running contest still prevents viewing another users submission" do
    @public_submission.update!(contest: contests(:four))
    subscribe id: @public_submission.id
    assert_rejected_without_data(@public_submission)
  end

  test "admin in single-contest mode cannot bypass hidden problem visibility" do
    @hidden_submission.update!(contest: contests(:four))
    stub_connection current_user: users(:adminOne), single_contest: contests(:four)
    subscribe id: @hidden_submission.id
    assert_rejected_without_data(@hidden_submission)
  end

  test "single-contest connection cannot subscribe to another contests submission" do
    stub_connection current_user: users(:adminOne), single_contest: contests(:four)
    subscribe id: @public_submission.id
    assert_rejected_without_data(@public_submission)
  end

  test "non-owner does not stream testdata messages on subscription or live update" do
    @public_submission.submission_testdata_results.update_all(message_type: "text", message: "secret")
    stub_connection current_user: users(:userTwo), single_contest: nil
    subscribe id: @public_submission.id
    assert_equal ["submission_#{@public_submission.id}_testdata"], subscription.streams.grep(/testdata/)
    send_live_testdata(@public_submission)
    payloads = testdata_payloads("submission_#{@public_submission.id}_testdata")
    assert_equal 2, payloads.size
    assert_empty payloads.flatten.select{|t| t.key?("message") || t.key?("message_type")}
  end

  test "owner streams testdata messages on subscription and live update" do
    @public_submission.submission_testdata_results.update_all(message_type: "text", message: "secret")
    stub_connection current_user: @public_submission.user, single_contest: nil
    subscribe id: @public_submission.id
    assert_has_stream "submission_#{@public_submission.id}_testdata_full"
    send_live_testdata(@public_submission)
    assert_equal ["secret", "live"], testdata_payloads("submission_#{@public_submission.id}_testdata_full").map{|p| p[0]["message"]}
  end

  test "anonymous visitor does not stream the compile message but an admin does" do
    assert_overall_messages(@public_submission, nil, "_public", {"CE" => [], "JCE" => []})
    assert_overall_messages(@public_submission, users(:adminOne), "", {"CE" => %w[stored live], "JCE" => %w[stored live]})
  end

  test "other user does not stream the compile message but the owner does except for JCE" do
    assert_overall_messages(@public_submission, users(:userTwo), "_public", {"CE" => [], "JCE" => []})
    assert_overall_messages(@public_submission, users(:userOne), "_nojce", {"CE" => %w[stored live], "JCE" => []})
  end

  test "unapproved teammate does not stream the compile message but an approved one does except for JCE" do
    submission = ended_contest_submission
    contest_registrations(:two).update!(approved: false)
    assert_overall_messages(submission, users(:userTwo), "_public", {"CE" => [], "JCE" => []})
    contest_registrations(:two).update!(approved: true)
    assert_overall_messages(submission, users(:userTwo), "_nojce", {"CE" => %w[stored live], "JCE" => []})
  end

  test "admin in single-contest mode does not stream the compile message of another user" do
    submission = ended_contest_submission
    assert_overall_messages(submission, users(:adminOne), "_public", {"CE" => [], "JCE" => []}, single_contest: submission.contest)
  end

  test "batch subscription does not stream the compile message to any viewer" do
    submission = ended_contest_submission
    [nil, users(:userOne), users(:userTwo), users(:userThree), users(:adminOne)].product([nil, submission.contest]).each do |user, single_contest|
      assert_overall_messages(submission, user, "_public", {"CE" => [], "JCE" => []}, single_contest: single_contest, batch: true)
    end
  end

  test "unknown and malformed ids are rejected" do
    unknown = Submission.maximum(:id) + 1
    [nil, users(:userOne), users(:adminOne)].product([nil, contests(:four)]).each do |user, single_contest|
      [unknown, [unknown], nil, {}, {id: 1}, "1", 1.5, true, [], [nil], [{id: 1}], [[1]], ["1"]].each do |id|
        stub_connection current_user: user, single_contest: single_contest
        subscribe id: id
        assert subscription.rejected?, id.inspect
        assert_no_streams
      end
    end
  end

  test "live subtask scores of a custom summary problem match a reload" do
    @public_submission.problem.update!(summary_type: :custom, summary_compiler: compilers(:c99))
    @public_submission.submission_testdata_results.where.not(position: 0).delete_all
    send_live_testdata(@public_submission)
    live = JSON.parse(broadcasts("submission_#{@public_submission.id}_subtasks").last)["subtask_scores"]
    assert_equal [true, false], live&.pluck("finished")
    assert_equal @public_submission.reload.get_subtask_result.as_json, live
  end

  private

  def ended_contest_submission
    contests(:four).update!(register_before: 1.minute.ago, end_time: 1.minute.ago)
    submissions(:team_submission_one).tap{|s| s.create_submission_subtask_result!(result: [])}
  end

  def assert_overall_messages(submission, user, suffix, expected, single_contest: nil, batch: false)
    expected.each do |result, messages|
      submission.reload.update!(result: result, message: "stored")
      ["", "_nojce", "_public"].each{|s| clear_messages("submission_#{submission.id}_overall#{s}")}
      stub_connection current_user: user, single_contest: single_contest
      subscribe id: batch ? [submission.id] : submission.id
      streams = subscription.streams.grep(/overall/)
      perform_judge_action(action: "submission_result", submission_id: submission.id, verdict: result, message: "live")
      payloads = streams.flat_map{|stream| broadcasts(stream)}.map{|b| JSON.parse(b)}
      assert_equal [result] * 2, payloads.pluck("result")
      assert_equal messages, payloads.select{|p| p.key?("message")}.pluck("message")
      assert_equal ["submission_#{submission.id}_overall#{suffix}"], streams
    end
  end

  def send_live_testdata(submission)
    submission.update!(result: "Validating")
    perform_judge_action(
      action: "td_result",
      submission_id: submission.id,
      results: [{position: 0, verdict: "AC", time: "0", rss: 0, vss: 0, score: 1_000_000, message_type: "text", message: "live"}]
    )
  end

  def perform_judge_action(data)
    @judge_server ||= JudgeServer.create!(name: "Live update judge", key: "live-update-key")
    FetchChannel.new(ActionCable::Channel::ConnectionStub.new(judge_server: @judge_server), "{}").perform_action(data.deep_stringify_keys)
  end

  def testdata_payloads(stream)
    broadcasts(stream).map{|b| JSON.parse(b)["testdata"]}
  end

  def assert_rejected_without_data(submission_record)
    assert subscription.rejected?
    assert_no_streams
    %w[subtasks testdata overall overall_nojce overall_public].each do |suffix|
      assert_empty broadcasts("submission_#{submission_record.id}_#{suffix}")
    end
  end
end

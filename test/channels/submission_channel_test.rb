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
    assert_has_stream "submission_#{@public_submission.id}_overall_nojce"
    assert_equal 1, broadcasts("submission_#{@public_submission.id}_overall_nojce").size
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
    assert_equal ["submission_#{@public_submission.id}_overall_nojce"], subscription.streams
    assert_empty broadcasts("submission_#{@hidden_submission.id}_overall_nojce")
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

  private

  def send_live_testdata(submission)
    submission.update!(result: "Validating")
    judge_server = JudgeServer.create!(name: "Live update judge", key: "live-update-key")
    FetchChannel.new(ActionCable::Channel::ConnectionStub.new(judge_server: judge_server), "{}").perform_action(
      "action" => "td_result",
      "submission_id" => submission.id,
      "results" => [{position: 0, verdict: "AC", time: "0", rss: 0, vss: 0, score: 1_000_000, message_type: "text", message: "live"}]
    )
  end

  def testdata_payloads(stream)
    broadcasts(stream).map{|b| JSON.parse(b)["testdata"]}
  end

  def assert_rejected_without_data(submission_record)
    assert subscription.rejected?
    assert_no_streams
    %w[subtasks testdata overall overall_nojce].each do |suffix|
      assert_empty broadcasts("submission_#{submission_record.id}_#{suffix}")
    end
  end
end

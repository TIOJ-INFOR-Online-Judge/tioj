require "test_helper"
require "minitest/mock"

class FetchChannelTest < ActionCable::Channel::TestCase
  class CallbackFailingFetchChannel < FetchChannel
    def subscribed
      raise "simulated subscription callback failure"
    end
  end

  test "accepts a valid judge server and processes its result" do
    judge_server = JudgeServer.create!(name: "Fetch channel test judge", key: "fetch-channel-test-key", online: false)
    connection = judge_connection(judge_server)
    identifier = subscribe_frame(connection, FetchChannel.name)
    submission = submissions(:ac)

    assert_equal judge_server, connection.judge_server
    assert_predicate judge_server.reload, :online?
    assert_includes connection.subscriptions.identifiers, identifier
    assert_changes -> { submission.reload.result }, from: "AC", to: "Validating" do
      perform_action(connection, identifier, action: "submission_result", submission_id: submission.id, verdict: "Validating")
    end
  end

  test "rejects a no-key subscription before retaining it" do
    connection = no_key_connection
    identifier = subscribe_frame(connection, FetchChannel.name)

    assert_nil connection.judge_server
    assert_empty connection.subscriptions.identifiers

    submission = submissions(:ac)
    assert_no_changes -> { submission.reload.result } do
      perform_action(connection, identifier, action: "submission_result", submission_id: submission.id, verdict: "Validating")
    end
  end

  test "a no-key subscription retained after a callback failure cannot change a verdict" do
    connection, identifier = callback_failed_connection
    submission = submissions(:ac)

    assert_no_changes -> { submission.reload.result } do
      perform_action(connection, identifier, action: "submission_result", submission_id: submission.id, verdict: "Validating")
    end
  end

  test "a no-key subscription retained after a callback failure cannot change testcase results" do
    connection, identifier = callback_failed_connection
    testcase_result = submission_testdata_results(:ac_1)

    assert_no_changes -> { testcase_result.reload.message } do
      perform_action(connection, identifier,
        action: "td_result",
        submission_id: testcase_result.submission_id,
        results: [{
          position: testcase_result.position,
          verdict: "AC",
          time: "0",
          rss: 0,
          vss: 0,
          score: 1_000_000,
          message_type: "text",
          message: "forged result"
        }]
      )
    end
  end

  test "a no-key subscription retained after a callback failure cannot update the queue" do
    connection, identifier = callback_failed_connection
    submission = submissions(:ac)

    assert_no_changes -> { submission.reload.updated_at } do
      perform_action(connection, identifier, action: "report_queued", submission_ids: [submission.id])
    end
  end

  test "a no-key subscription retained after a callback failure cannot fetch work" do
    connection, identifier = callback_failed_connection
    submission = submissions(:ac)
    submission.update!(result: "waiting", priority: 1_000_000)

    assert_no_changes -> { submission.reload.result } do
      perform_action(connection, identifier, action: "fetch_submission")
    end
  end

  test "fetch_submission skips a claimed submission and retries the next waiting submission" do
    judge_server = JudgeServer.create!(name: "Fetch race test judge", key: "fetch-race-test-key", online: true)
    stub_connection judge_server: judge_server
    subscribe

    Submission.where(result: "waiting").update_all(result: "AC")
    first_submission = submissions(:ac)
    first_submission.update!(result: "waiting", priority: 1_000_000)
    second_submission = submissions(:invisible)
    second_submission.update!(result: "waiting", priority: 500_000)

    original_lock = Submission.method(:with_advisory_lock)
    intercepted = false
    lock_stub = lambda do |name, *args, **kwargs, &block|
      if !intercepted && name == first_submission.id.to_s
        intercepted = true
        Submission.where(id: first_submission.id).update_all(result: "Validating")
      end
      original_lock.call(name, *args, **kwargs, &block)
    end

    Submission.stub(:with_advisory_lock, lock_stub) do
      perform :fetch_submission
    end

    assert_equal "Validating", first_submission.reload.result
    assert_empty broadcasts("submission_#{first_submission.id}_overall")
    assert_equal "received", second_submission.reload.result
    fetched = broadcasts("fetch_#{judge_server.id}").map { |b| JSON.parse(b) }
    assert_equal [second_submission.id], fetched.map { |msg| msg.dig("data", "submission_id") }
  end

  test "fetch_submission skips a submission deleted before the advisory lock is acquired" do
    judge_server = JudgeServer.create!(name: "Fetch delete race judge", key: "fetch-delete-race-key", online: true)
    stub_connection judge_server: judge_server
    subscribe

    Submission.where(result: "waiting").update_all(result: "AC")
    submission = submissions(:ac)
    submission.update!(result: "waiting", priority: 1_000_000)

    original_lock = Submission.method(:with_advisory_lock)
    lock_stub = lambda do |name, *args, **kwargs, &block|
      Submission.where(id: submission.id).delete_all if name == submission.id.to_s
      original_lock.call(name, *args, **kwargs, &block)
    end

    Submission.stub(:with_advisory_lock, lock_stub) do
      perform :fetch_submission
    end

    assert_empty broadcasts("fetch_#{judge_server.id}")
  end

  test "td_result does not broadcast nil subtask_scores on custom-summary problems" do
    judge_server = JudgeServer.create!(name: "Fetch custom summary judge", key: "fetch-custom-summary-key", online: true)
    stub_connection judge_server: judge_server
    subscribe

    submission = submissions(:ac)
    submission.problem.update!(summary_type: :custom, summary_compiler: compilers(:c99))
    submission.update!(result: "Validating")

    perform :td_result,
      submission_id: submission.id,
      results: [{
        position: 0,
        verdict: "AC",
        time: "100",
        rss: 1024,
        vss: 2048,
        score: 1_000_000,
        message_type: nil,
        message: nil
      }]

    assert_empty broadcasts("submission_#{submission.id}_subtasks")
    assert_equal 1, broadcasts("submission_#{submission.id}_testdata").size
    assert_equal 1, broadcasts("submission_#{submission.id}_overall").size
  end

  private

  def no_key_connection
    env = Rack::MockRequest.env_for("/cable")
    env["rack.session"] = {}
    ApplicationCable::Connection.new(ActionCable.server, env).tap(&:connect)
  end

  def judge_connection(judge_server)
    env = Rack::MockRequest.env_for("/cable?key=#{judge_server.key}&version=2.5.0")
    ApplicationCable::Connection.new(ActionCable.server, env).tap(&:connect)
  end

  def callback_failed_connection
    connection = no_key_connection
    identifier = subscribe_frame(connection, CallbackFailingFetchChannel.name)

    assert_includes connection.subscriptions.identifiers, identifier
    [connection, identifier]
  end

  def subscribe_frame(connection, channel)
    identifier = {channel: channel}.to_json
    connection.handle_channel_command(raw_command(command: "subscribe", identifier: identifier))
    identifier
  end

  def perform_action(connection, identifier, data)
    connection.handle_channel_command(raw_command(command: "message", identifier: identifier, data: data))
  end

  def raw_command(command:, identifier:, data: nil)
    payload = {command: command, identifier: identifier}
    payload[:data] = data.to_json if data
    JSON.parse(payload.to_json)
  end
end

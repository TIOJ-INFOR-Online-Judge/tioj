require "test_helper"
require "socket"
require "json"
require "timeout"
require "puma"
require "websocket/driver"

class SubmissionChannelConcurrencyTest < ActiveSupport::TestCase
  CLIENT_COUNT = 200
  TOTAL_TIMEOUT = 10
  IO_TIMEOUT = 10

  class CableClient
    attr_reader :url

    def initialize(port)
      @url = "ws://127.0.0.1:#{port}/cable"
      @socket = TCPSocket.new("127.0.0.1", port)
      @mutex = Mutex.new
      @messages = Queue.new
      @confirmed = Queue.new
      @open = Queue.new
      @closed = false

      @driver = WebSocket::Driver.client(self)
      @driver.on(:open) { @open << true }
      @driver.on(:message) do |event|
        payload = JSON.parse(event.data)
        next if payload["type"] == "ping" || payload["type"] == "welcome"
        if payload["type"] == "confirm_subscription"
          @confirmed << true
        elsif payload["type"] == "reject_subscription"
          @confirmed << :rejected
        else
          @messages << payload["message"]
        end
      end
      @driver.on(:close) { @closed = true }

      @reader = Thread.new do
        loop do
          break if @closed
          data = @socket.readpartial(16384)
          @mutex.synchronize { @driver.parse(data) }
        end
      rescue EOFError, IOError, Errno::ECONNRESET, Errno::EPIPE
        @closed = true
      end

      @mutex.synchronize { @driver.start }
      Timeout.timeout(IO_TIMEOUT) { @open.pop }
    rescue StandardError
      close
      raise
    end

    def write(data)
      @socket.write(data)
    end

    def subscribe(identifier)
      frame = JSON.generate(command: "subscribe", identifier: JSON.generate(identifier))
      @mutex.synchronize { @driver.text(frame) }
    end

    def wait_confirmed(timeout: IO_TIMEOUT)
      result = Timeout.timeout(timeout) { @confirmed.pop }
      raise "Subscription rejected" if result == :rejected
    end

    def wait_for_message(timeout: IO_TIMEOUT, &predicate)
      Timeout.timeout(timeout) do
        loop do
          msg = @messages.pop
          return msg if predicate.nil? || predicate.call(msg)
        end
      end
    end

    def drain_messages
      drained = []
      drained << @messages.pop(true) until @messages.empty?
      drained
    rescue ThreadError
      drained
    end

    def close
      @closed = true
      @mutex.synchronize { @driver&.close } rescue nil
      @socket&.close rescue nil
      @reader&.join(1)
    end
  end

  test "N real WebSocket subscribers complete within timeout without O(N^2) broadcast storm" do
    submission = submissions(:ac)

    cable_config = ActionCable::Server::Configuration.new
    cable_config.cable = { "adapter" => "async" }
    cable_config.connection_class = -> { ApplicationCable::Connection }
    cable_config.disable_request_forgery_protection = true
    cable_config.logger = Logger.new(IO::NULL)
    cable_server = ActionCable::Server::Base.new(config: cable_config)

    original_server = ActionCable.server
    puma = nil
    clients = []
    identifier = { channel: "SubmissionChannel", id: submission.id }

    begin
      ActionCable.instance_variable_set(:@server, cable_server)
      puma = Puma::Server.new(cable_server)
      port = puma.add_tcp_listener("127.0.0.1", 0).addr[1]
      puma.run

      Timeout.timeout(TOTAL_TIMEOUT) do
        CLIENT_COUNT.times do
          client = CableClient.new(port)
          clients << client
          client.subscribe(identifier)
          client.wait_confirmed
        end
      end

      # Drain initial payloads, then verify a live broadcast reaches every connected subscriber.
      clients.each(&:drain_messages)

      SubmissionChannel.broadcast_testdata(
        submission.id,
        [{ position: 999, result: "AC", time: 1, rss: 100, vss: 100, score: 100, message_type: "text", message: "secret" }],
        false
      )

      clients.each do |client|
        msg = client.wait_for_message { |m| m.is_a?(Hash) && m["testdata"]&.any? { |t| t["position"] == 999 } }
        testdata = msg["testdata"]
        assert_equal 1, testdata.size
        assert_equal "AC", testdata[0]["result"]
        assert_not testdata[0].key?("message")
      end
    ensure
      clients.each(&:close)
      puma&.stop(true)
      cable_server.restart
      ActionCable.instance_variable_set(:@server, original_server)
    end
  end
end

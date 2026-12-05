require "test_helper"
require "minitest/mock"

class Chat::GeminiClientTest < ActiveSupport::TestCase
  KEY = "test-key-123".freeze

  # Stands in for the connection that Net::HTTP.start hands to its block.
  class FakeConnection
    attr_reader :requests

    def initialize(response)
      @response = response
      @requests = []
    end

    def request(request)
      @requests << request
      @response
    end
  end

  def reply(klass, code, message, body)
    klass.new("1.1", code, message).tap do |response|
      response.instance_variable_set(:@read, true)
      response.instance_variable_set(:@body, body)
    end
  end

  # Runs the block with Net::HTTP.start replaced; returns the options it was called with.
  def with_connection(connection)
    seen = {}
    starter = lambda do |*args, **options, &use|
      seen[:args] = args
      seen[:options] = options
      use.call(connection)
    end
    Net::HTTP.stub(:start, starter) { yield }
    seen
  end

  def client = Chat::GeminiClient.new(api_key: KEY)

  test "POSTs the payload as JSON with the key in a header, never in the URL, and returns the parsed reply" do
    connection = FakeConnection.new(reply(Net::HTTPOK, "200", "OK", { status: "completed" }.to_json))
    result = nil

    with_connection(connection) { result = client.interact({ model: "m", input: "hi" }) }

    request = connection.requests.sole
    assert_equal "POST", request.method
    assert_equal "/v1beta/interactions", request.path
    assert_equal KEY, request["x-goog-api-key"]
    assert_equal "application/json", request["Content-Type"]
    assert_equal({ "model" => "m", "input" => "hi" }, JSON.parse(request.body))
    assert_equal({ "status" => "completed" }, result)
  end

  test "talks to Google over HTTPS with short timeouts so a slow reply cannot hang the chat" do
    connection = FakeConnection.new(reply(Net::HTTPOK, "200", "OK", "{}"))

    seen = with_connection(connection) { client.interact({}) }

    assert_equal [ "generativelanguage.googleapis.com", 443 ], seen[:args]
    assert_equal true, seen[:options][:use_ssl]
    assert_operator seen[:options][:open_timeout], :<=, 10
    assert_operator seen[:options][:read_timeout], :<=, 30
  end

  test "an error status raises an Error carrying the status, and the message never contains the key" do
    { "401" => Net::HTTPUnauthorized, "429" => Net::HTTPTooManyRequests, "503" => Net::HTTPServiceUnavailable }.each do |code, klass|
      connection = FakeConnection.new(reply(klass, code, "x", { error: { message: "secret #{KEY}" } }.to_json))

      error = nil
      with_connection(connection) do
        error = assert_raises(Chat::GeminiClient::Error) { client.interact({}) }
      end

      assert_equal code.to_i, error.status
      assert_not_includes error.message, KEY
    end
  end

  test "network problems raise an Error with no status" do
    [ Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError ].each do |problem|
      Net::HTTP.stub(:start, ->(*, **, &_) { raise problem }) do
        error = assert_raises(Chat::GeminiClient::Error) { client.interact({}) }
        assert_nil error.status
      end
    end
  end

  test "a reply that is not JSON raises an Error instead of crashing" do
    connection = FakeConnection.new(reply(Net::HTTPOK, "200", "OK", "<html>oops</html>"))

    with_connection(connection) do
      assert_raises(Chat::GeminiClient::Error) { client.interact({}) }
    end
  end
end

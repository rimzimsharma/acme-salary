require "net/http"
require "json"

module Chat
  # A minimal client for Google's Gemini "Interactions" API, using only Ruby's standard library.
  # The key goes in a request header, never in the URL, and no error message ever contains it.
  class GeminiClient
    ENDPOINT = URI("https://generativelanguage.googleapis.com/v1beta/interactions")
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 25

    # status is the HTTP status, or nil when the request never got an answer (network trouble, bad reply).
    class Error < StandardError
      attr_reader :status

      def initialize(message, status: nil)
        super(message)
        @status = status
      end
    end

    NETWORK_PROBLEMS = [ Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError ].freeze

    def initialize(api_key: ENV["GEMINI_API_KEY"])
      @api_key = api_key
    end

    def interact(payload)
      request = Net::HTTP::Post.new(ENDPOINT.request_uri, "Content-Type" => "application/json", "x-goog-api-key" => @api_key.to_s)
      request.body = payload.to_json

      response = Net::HTTP.start(ENDPOINT.host, ENDPOINT.port, use_ssl: true, open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
        http.request(request)
      end
      raise Error.new("Gemini request failed (#{response.code})", status: response.code.to_i) unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)
    rescue *NETWORK_PROBLEMS
      raise Error, "Could not reach Gemini"
    rescue JSON::ParserError
      raise Error, "Gemini sent a reply that could not be read"
    end
  end
end

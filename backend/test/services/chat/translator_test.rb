require "test_helper"

class Chat::TranslatorTest < ActiveSupport::TestCase
  Block = Struct.new(:type, :name, :input)
  Reply = Struct.new(:content, :stop_reason)

  # Stands in for Anthropic::Client: records what it was sent and returns a scripted reply or raises a scripted error.
  class FakeClaude
    attr_reader :calls

    def initialize(reply: nil, error: nil)
      @reply = reply
      @error = error
      @calls = []
    end

    def messages = self

    def create(**params)
      @calls << params
      raise @error if @error

      @reply
    end
  end

  def form_filled(input)
    Reply.new([ Block.new(:tool_use, "search_employees", input) ], :tool_use)
  end

  def translate(question, reply: nil, error: nil)
    fake = FakeClaude.new(reply: reply, error: error)
    [ Chat::Translator.new(client: fake).call(question), fake ]
  end

  test "sends the question, an instruction and the field form to Haiku, and nothing from the database" do
    _, fake = translate("India, above average for role", reply: form_filled({}))

    params = fake.calls.sole
    assert_equal "claude-haiku-5-5", params[:model]
    assert_equal [ { role: "user", content: "India, above average for role" } ], params[:messages]
    assert_equal [ Chat::FilterSpec.tool_schema ], params[:tools]
    assert_includes params[:system_], "search_employees"
    assert_not params.key?(:temperature), "this model rejects non-default sampling settings"
  end

  test "returns the checked filters when Claude fills in the form, and reports what it dropped" do
    create_employee(country: "India")

    translation, = translate("x", reply: form_filled("country" => "india", "above_role_average" => true, "salary_raise" => 10))

    assert translation.understood?
    assert_equal({ country: "India", above_role_average: true }, translation.filters)
    assert_equal %w[salary_raise], translation.ignored
  end

  test "does not understand when Claude answers in plain text instead of filling in the form" do
    reply = Reply.new([ Block.new(:text, nil, nil) ], :end_turn)

    translation, = translate("what is the meaning of life", reply: reply)

    assert_not translation.understood?
    assert_equal({}, translation.filters)
    assert_predicate translation.message, :present?
  end

  test "does not run an unfiltered search when nothing Claude returned survives the checks" do
    translation, = translate("people in Narnia", reply: form_filled("country" => "Narnia"))

    assert_not translation.understood?
    assert_equal %w[country], translation.ignored
  end

  test "does not understand when Claude refuses, even if the reply carries a filled-in form" do
    refused = Reply.new([ Block.new(:tool_use, "search_employees", { "seniority" => "senior" }) ], :refusal)

    translation, = translate("x", reply: refused)

    assert_not translation.understood?
    assert_equal({}, translation.filters)
    assert_predicate translation.message, :present?
  end

  test "ignores a tool call that is not the search form" do
    other_tool = Reply.new([ Block.new(:tool_use, "delete_everything", { "seniority" => "senior" }) ], :tool_use)

    translation, = translate("x", reply: other_tool)

    assert_not translation.understood?
  end

  test "an empty or oversized question never reaches the API" do
    blank, fake_blank = translate("   ")
    long, fake_long = translate("a" * (Chat::Translator::MAX_QUESTION_LENGTH + 1))

    assert_not blank.understood?
    assert_not long.understood?
    assert_empty fake_blank.calls
    assert_empty fake_long.calls
    assert_not_equal blank.message, long.message
  end

  test "a question exactly at the length limit is accepted" do
    translation, fake = translate("a" * Chat::Translator::MAX_QUESTION_LENGTH, reply: form_filled("seniority" => "senior"))

    assert translation.understood?
    assert_equal 1, fake.calls.size
  end

  test "API failures become a Chat::Translator::Unavailable with a plain message for each cause" do
    url = URI("https://api.anthropic.com/v1/messages")
    errors = {
      bad_key: Anthropic::Errors::AuthenticationError.new(url: url, status: 401, headers: {}, body: nil, request: nil, response: nil),
      busy: Anthropic::Errors::RateLimitError.new(url: url, status: 429, headers: {}, body: nil, request: nil, response: nil),
      offline: Anthropic::Errors::APIConnectionError.new(url: url)
    }

    messages = errors.map do |_cause, error|
      raised = assert_raises(Chat::Translator::Unavailable) { translate("x", error: error) }
      raised.message
    end

    assert_equal 3, messages.uniq.size, "each cause should get its own message"
    assert messages.none? { |message| message.match?(/Anthropic::|\b401\b|\b429\b/) }, "no technical details for the user"
  end
end

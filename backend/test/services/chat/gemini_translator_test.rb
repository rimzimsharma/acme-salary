require "test_helper"

class Chat::GeminiTranslatorTest < ActiveSupport::TestCase
  # Stands in for Chat::GeminiClient: records what it was sent and returns a scripted reply or raises a scripted error.
  class FakeGemini
    attr_reader :calls

    def initialize(reply: nil, error: nil)
      @reply = reply
      @error = error
      @calls = []
    end

    def interact(payload)
      @calls << payload
      raise @error if @error

      @reply
    end
  end

  def form_filled(arguments)
    { "status" => "requires_action", "steps" => [ { "type" => "thought" }, { "type" => "function_call", "name" => "search_employees", "arguments" => arguments } ] }
  end

  def translate(question, reply: nil, error: nil)
    fake = FakeGemini.new(reply: reply, error: error)
    [ Chat::GeminiTranslator.new(client: fake).call(question), fake ]
  end

  def with_model_env(value)
    original = ENV["GEMINI_MODEL"]
    ENV["GEMINI_MODEL"] = value
    yield
  ensure
    ENV["GEMINI_MODEL"] = original
  end

  test "sends the question, an instruction and the field form, and nothing from the database" do
    _, fake = translate("India, above average for role", reply: form_filled({}))

    payload = fake.calls.sole
    assert_equal "India, above average for role", payload[:input]
    assert_includes payload[:system_instruction], "search_employees"

    tool = payload[:tools].sole
    assert_equal "function", tool[:type]
    assert_equal "search_employees", tool[:name]
    assert_equal "object", tool[:parameters][:type]
    assert_equal Chat::FilterSpec::FIELDS.keys.sort, tool[:parameters][:properties].keys.sort
    assert_equal Employee::SENIORITIES, tool[:parameters][:properties][:seniority][:enum]
  end

  test "uses a default model, which GEMINI_MODEL can override" do
    with_model_env(nil) do
      _, fake = translate("x", reply: form_filled({}))
      assert_equal "gemini-3.1-flash-lite", fake.calls.sole[:model]
    end

    with_model_env("gemini-other") do
      _, fake = translate("x", reply: form_filled({}))
      assert_equal "gemini-other", fake.calls.sole[:model]
    end

    with_model_env("") do
      _, fake = translate("x", reply: form_filled({}))
      assert_equal "gemini-3.1-flash-lite", fake.calls.sole[:model], "an empty setting means the default"
    end
  end

  test "returns the checked filters when Gemini fills in the form, and reports what it dropped" do
    create_employee(country: "India")

    translation, = translate("x", reply: form_filled("country" => "india", "above_role_average" => true, "salary_raise" => 10))

    assert translation.understood?
    assert_equal({ country: "India", above_role_average: true }, translation.filters)
    assert_equal %w[salary_raise], translation.ignored
  end

  test "does not understand when Gemini answers in plain text instead of calling the function" do
    reply = { "status" => "completed", "steps" => [ { "type" => "model_output", "content" => [ { "type" => "text", "text" => "Hello" } ] } ] }

    translation, = translate("what is the meaning of life", reply: reply)

    assert_not translation.understood?
    assert_equal({}, translation.filters)
    assert_predicate translation.message, :present?
  end

  test "does not run an unfiltered search when nothing Gemini returned survives the checks" do
    translation, = translate("people in Narnia", reply: form_filled("country" => "Narnia"))

    assert_not translation.understood?
    assert_equal %w[country], translation.ignored
  end

  test "ignores a function call that is not the search form, and a reply with no steps" do
    other = { "steps" => [ { "type" => "function_call", "name" => "delete_everything", "arguments" => { "seniority" => "senior" } } ] }

    wrong_step = { "steps" => [ { "type" => "function_result", "name" => "search_employees", "arguments" => { "seniority" => "senior" } } ] }

    assert_not translate("x", reply: other).first.understood?
    assert_not translate("x", reply: wrong_step).first.understood?
    assert_not translate("x", reply: {}).first.understood?
    assert_not translate("x", reply: { "steps" => nil }).first.understood?
  end

  test "an empty or oversized question never reaches Google" do
    _, fake_blank = translate("   ")
    _, fake_long = translate("a" * (Chat::Translator::MAX_QUESTION_LENGTH + 1))

    assert_empty fake_blank.calls
    assert_empty fake_long.calls
  end

  test "failures become Unavailable with a plain message for each cause, and no technical details" do
    cases = {
      401 => Chat::Translator::BAD_KEY_MESSAGE,
      403 => Chat::Translator::BAD_KEY_MESSAGE,
      429 => Chat::Translator::BUSY_MESSAGE,
      503 => Chat::Translator::BUSY_MESSAGE,
      500 => Chat::Translator::UNREACHABLE_MESSAGE,
      400 => Chat::Translator::UNREACHABLE_MESSAGE,
      nil => Chat::Translator::UNREACHABLE_MESSAGE
    }

    cases.each do |status, expected|
      error = Chat::GeminiClient::Error.new("Gemini request failed (#{status})", status: status)
      raised = assert_raises(Chat::Translator::Unavailable) { translate("x", error: error) }

      assert_equal expected, raised.message, "status #{status.inspect}"
    end
  end
end

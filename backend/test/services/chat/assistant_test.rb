require "test_helper"

class Chat::AssistantTest < ActiveSupport::TestCase
  Translation = Chat::Translator::Translation

  # A translator that returns a scripted translation, or raises a scripted error.
  StubTranslator = Struct.new(:translation, :error) do
    def call(_question)
      raise error if error

      translation
    end
  end

  def understood(filters, ignored: [])
    Translation.new(status: :ok, filters: filters, ignored: ignored)
  end

  def not_understood(message, ignored: [])
    Translation.new(status: :not_understood, filters: {}, ignored: ignored, message: message)
  end

  def assistant_with(translation: nil, error: nil)
    Chat::Assistant.new(translator: StubTranslator.new(translation, error))
  end

  # Sets both provider keys for the block (nil removes one) and restores whatever was there before.
  def with_keys(gemini: nil, anthropic: nil)
    originals = ENV.values_at("GEMINI_API_KEY", "ANTHROPIC_API_KEY")
    ENV["GEMINI_API_KEY"] = gemini
    ENV["ANTHROPIC_API_KEY"] = anthropic
    yield
  ensure
    ENV["GEMINI_API_KEY"], ENV["ANTHROPIC_API_KEY"] = originals
  end

  test "searches with the filters the translator found and returns the matching employees and their count" do
    match = create_employee(country: "India")
    create_employee(country: "Germany", currency: "EUR")

    answer = assistant_with(translation: understood({ country: "India" })).ask("people in India")

    assert answer.understood?
    assert_equal [ match ], answer.employees
    assert_equal 1, answer.total
    assert_equal({ country: "India" }, answer.filters)
  end

  test "returns only a short preview but counts every match" do
    (Chat::Assistant::PREVIEW_LIMIT + 2).times { create_employee(country: "India") }

    answer = assistant_with(translation: understood({ country: "India" })).ask("India")

    assert_equal Chat::Assistant::PREVIEW_LIMIT, answer.employees.size
    assert_equal Chat::Assistant::PREVIEW_LIMIT + 2, answer.total
  end

  test "passes along the fields the translator ignored" do
    create_employee

    answer = assistant_with(translation: understood({ country: "India" }, ignored: %w[salary_raise])).ask("x")

    assert_equal %w[salary_raise], answer.ignored
  end

  test "does not search when the question was not understood, so it never shows everyone as a match" do
    create_employee

    answer = assistant_with(translation: not_understood("Try naming a country.", ignored: %w[country])).ask("gibberish")

    assert_not answer.understood?
    assert_equal "Try naming a country.", answer.message
    assert_equal %w[country], answer.ignored
    assert_empty answer.employees
    assert_equal 0, answer.total
  end

  test "answers the example question end to end with the keyword translator" do
    create_employee(country: "India", annual_salary: 1_000_000)
    create_employee(country: "India", annual_salary: 3_000_000)
    top = Employee.find_by!(annual_salary: 3_000_000)

    answer = Chat::Assistant.new(translator: Chat::KeywordTranslator.new)
                            .ask("Show me employees in India earning above the average salary for their role")

    assert_equal [ top ], answer.employees
    assert_equal({ country: "India", above_role_average: true }, answer.filters)
    assert_equal :keyword, answer.mode
  end

  test "falls back to keyword matching, with a notice, when the AI assistant is unavailable" do
    create_employee(country: "India")
    unavailable = Chat::Translator::Unavailable.new("The AI assistant is busy right now.")

    answer = assistant_with(error: unavailable).ask("people in India")

    assert answer.understood?
    assert_equal :keyword, answer.mode
    assert_equal 1, answer.total
    assert_includes answer.notice, "The AI assistant is busy right now."
    assert_includes answer.notice, "keyword"
  end

  test "still reports a clear message when the fallback cannot understand either" do
    unavailable = Chat::Translator::Unavailable.new("The AI assistant could not be reached.")

    answer = assistant_with(error: unavailable).ask("tell me a joke")

    assert_not answer.understood?
    assert_predicate answer.message, :present?
    assert_includes answer.notice, "could not be reached"
  end

  test "uses Gemini when its key is set, otherwise Claude when its key is set, otherwise keyword matching" do
    with_keys(gemini: "g-test") do
      assert_instance_of Chat::GeminiTranslator, Chat::Assistant.default_translator
      assert_equal :ai, Chat::Assistant.new.ask("   ").mode
    end

    with_keys(anthropic: "sk-ant-test") do
      assert_instance_of Chat::Translator, Chat::Assistant.default_translator
      assert_equal :ai, Chat::Assistant.new.ask("   ").mode
    end

    with_keys(gemini: "g-test", anthropic: "sk-ant-test") do
      assert_instance_of Chat::GeminiTranslator, Chat::Assistant.default_translator
    end

    [ nil, "", "  " ].each do |missing|
      with_keys(gemini: missing, anthropic: missing) do
        assert_instance_of Chat::KeywordTranslator, Chat::Assistant.default_translator
        assert_equal :keyword, Chat::Assistant.new.ask("   ").mode
      end
    end
  end
end

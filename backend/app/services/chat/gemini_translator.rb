module Chat
  # The same job as Translator, done by Google's Gemini. Only the provider-specific parts differ: how the request is
  # sent and where the filled-in form is found in the reply. The question checks, the validation of the AI's answer
  # and the user-facing messages are all inherited.
  class GeminiTranslator < Translator
    DEFAULT_MODEL = "gemini-3.1-flash-lite".freeze

    private

    def client
      @client ||= GeminiClient.new
    end

    def model
      ENV["GEMINI_MODEL"].presence || DEFAULT_MODEL
    end

    def ask(text)
      client.interact(model: model, system_instruction: SYSTEM_PROMPT, input: text, tools: [ function_declaration ])
    rescue GeminiClient::Error => error
      raise Unavailable, message_for(error.status)
    end

    # The same field list the validator uses, in the shape Gemini expects.
    def function_declaration
      schema = FilterSpec.tool_schema
      {
        type: "function", name: schema[:name], description: schema[:description],
        parameters: { type: "object", properties: schema[:input_schema][:properties] }
      }
    end

    def message_for(status)
      case status
      when 401, 403 then BAD_KEY_MESSAGE
      when 429, 503 then BUSY_MESSAGE
      else UNREACHABLE_MESSAGE
      end
    end

    def refused?(_reply)
      false
    end

    def form_input(reply)
      call = Array(reply["steps"]).find { |step| step["type"] == "function_call" && step["name"] == FilterSpec.tool_schema[:name] }
      call && call["arguments"]
    end
  end
end

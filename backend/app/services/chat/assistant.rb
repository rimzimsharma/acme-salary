module Chat
  # Answers one question: translate it into filters, then run the ordinary employee search with them.
  # Which translator is used (Claude, or plain keyword rules) is decided here and nowhere else.
  class Assistant
    PREVIEW_LIMIT = 10

    Answer = Struct.new(:mode, :understood, :filters, :ignored, :message, :notice, :employees, :total, keyword_init: true) do
      def understood? = understood
    end

    # Gemini if its key is configured, else Claude if its key is, else the keyword rules, which need no key.
    def self.default_translator
      if ENV["GEMINI_API_KEY"].present? then GeminiTranslator.new
      elsif ENV["ANTHROPIC_API_KEY"].present? then Translator.new
      else KeywordTranslator.new
      end
    end

    def initialize(translator: self.class.default_translator)
      @translator = translator
    end

    def ask(question)
      translation, mode, notice = translate(question)

      # Never search with empty filters: that would show everyone as if they matched.
      unless translation.understood?
        return Answer.new(mode: mode, understood: false, filters: {}, ignored: translation.ignored,
                          message: translation.message, notice: notice, employees: [], total: 0)
      end

      result = EmployeeSearch.new(translation.filters.merge(per_page: PREVIEW_LIMIT)).call
      Answer.new(mode: mode, understood: true, filters: translation.filters, ignored: translation.ignored,
                 notice: notice, employees: result.records, total: result.total)
    end

    private

    # Returns the translation, which translator produced it, and a notice if we had to fall back.
    def translate(question)
      [ @translator.call(question), mode_of(@translator), nil ]
    rescue Translator::Unavailable => error
      [ KeywordTranslator.new.call(question), :keyword, "#{error.message} I used basic keyword matching instead." ]
    end

    def mode_of(translator)
      translator.is_a?(KeywordTranslator) ? :keyword : :ai
    end
  end
end

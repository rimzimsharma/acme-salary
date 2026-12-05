module Chat
  # The no-AI translator: finds filters in a question with fixed rules. It needs no API key and costs nothing, so the
  # chatbot works for anyone who clones the repo. It understands fewer phrasings than the Claude translator, but its
  # result has the same shape, and everything it finds goes through the same FilterSpec.clean checks.
  class KeywordTranslator
    MIN_WORDS = "above|over|more than|greater than|higher than|at least|minimum of|minimum|min".freeze
    MAX_WORDS = "below|under|less than|lower than|at most|maximum of|maximum|max|up to".freeze
    AMOUNT = /[$₹£€]?\s*(\d[\d,]*(?:\.\d+)?)\s*(k|m|lakhs?|lacs?|crores?)?\b/i
    MULTIPLIERS = { "k" => 1_000, "m" => 1_000_000, "lakh" => 100_000, "lac" => 100_000, "crore" => 10_000_000 }.freeze
    MIN_PLAUSIBLE_SALARY = 1_000 # so "hired over 5 years ago" is not read as a salary of 5

    ABOVE_AVERAGE = /\b(?:above|over|more than|higher than|greater than)\s+(?:the\s+|their\s+)?(?:role\s+|peer\s+|job\s+)?average\b/i
    INCLUDING_INACTIVE = /\b(?:including|include|plus)\s+(?:the\s+)?(?:inactive|former)\b/i
    INACTIVE = /\b(?:inactive|former|left|terminated)\b/i

    def call(question)
      text = question.to_s
      raw = {}
      ambiguous = []

      # Job titles first, then cut them out of the text: the "Sales" in "Sales Manager" is part of the title, so it
      # must not also count as the Sales department.
      titles = mentioned_values(:job_title, text)
      pick(:job_title, titles, raw, ambiguous)
      without_titles = titles.reduce(text) { |rest, title| rest.gsub(/\b#{Regexp.escape(title)}s?\b/i, " ") }
      %i[country department].each { |field| pick(field, mentioned_values(field, without_titles), raw, ambiguous) }

      pick(:seniority, Employee::SENIORITIES.select { |level| text.match?(/\b#{level}s?\b/i) }, raw, ambiguous)
      raw[:status] = status_in(text)
      raw.merge!(salary_limits(text))
      raw[:above_role_average] = true if text.match?(ABOVE_AVERAGE)

      cleaned = FilterSpec.clean(raw.compact)
      ignored = cleaned.ignored + ambiguous
      return not_understood(ignored) if cleaned.filters.empty?

      Translator::Translation.new(status: :ok, filters: cleaned.filters, ignored: ignored)
    end

    private

    # One value per field: two matches (for example two countries) cannot be expressed, so the field is dropped.
    def pick(field, found, raw, ambiguous)
      ambiguous << field.to_s if found.size > 1
      raw[field] = found.first if found.size == 1
    end

    def mentioned_values(field, text)
      Employee.distinct.pluck(field).select { |value| mentioned?(value, text) }
    end

    # Whole-word match. Names of one or two letters (HR, IT) must be typed in their own case, because "it" is an
    # ordinary word. Longer names ignore case and accept a plural ("software engineers").
    def mentioned?(value, text)
      escaped = Regexp.escape(value)
      value.length <= 2 ? text.match?(/\b#{escaped}\b/) : text.match?(/\b#{escaped}s?\b/i)
    end

    def status_in(text)
      if text.match?(INCLUDING_INACTIVE) then "all"
      elsif text.match?(INACTIVE) then "inactive"
      end
    end

    def salary_limits(text)
      limits = {}
      if (between = text.match(/\bbetween\s+#{AMOUNT.source}\s+and\s+#{AMOUNT.source}/i))
        limits[:min_salary] = amount(between[1], between[2])
        limits[:max_salary] = amount(between[3], between[4])
      else
        limits[:min_salary] = limit_after(MIN_WORDS, text)
        limits[:max_salary] = limit_after(MAX_WORDS, text)
      end
      limits.transform_values { |value| value if value && value >= MIN_PLAUSIBLE_SALARY }
    end

    def limit_after(words, text)
      match = text.match(/\b(?:#{words})\s+#{AMOUNT.source}/i)
      amount(match[1], match[2]) if match
    end

    def amount(number, suffix)
      multiplier = MULTIPLIERS.fetch(suffix.to_s.downcase.delete_suffix("s"), 1)
      (number.delete(",").to_f * multiplier).round
    end

    def not_understood(ignored)
      Translator::Translation.new(
        status: :not_understood, filters: {}, ignored: ignored,
        message: "I could not find anything to search for. Try naming a country, department, job title, seniority or salary."
      )
    end
  end
end

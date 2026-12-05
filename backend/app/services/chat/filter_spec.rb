module Chat
  # The one list of filters the chatbot may use. It is used twice:
  #   - tool_schema describes the fields to the AI, so it knows what form to fill in;
  #   - clean checks whatever the AI sends back, so nothing outside this list reaches the search.
  # The AI's answer is never trusted: it only ever becomes values that pass the checks below.
  class FilterSpec
    Result = Struct.new(:filters, :ignored, keyword_init: true)

    STATUSES = %w[active inactive all].freeze

    FIELDS = {
      country: { type: "string", description: "Country name, for example India. Use only for a country the user named." },
      department: { type: "string", description: "Department name, for example Engineering or Sales." },
      job_title: { type: "string", description: "Exact job title, for example Software Engineer." },
      seniority: { type: "string", enum: Employee::SENIORITIES, description: "Seniority level." },
      status: { type: "string", enum: STATUSES,
                description: "active (the default when the user says nothing), inactive for people who have left, or all." },
      min_salary: { type: "integer", description: "Lowest annual salary, in the employee's own currency, as a whole number." },
      max_salary: { type: "integer", description: "Highest annual salary, in the employee's own currency, as a whole number." },
      above_role_average: { type: "boolean",
                            description: "true when the user wants people paid more than the average for their job title." }
    }.freeze

    # Columns whose values are checked against what really exists in the data.
    DATA_FIELDS = %i[country department job_title].freeze

    def self.tool_schema
      {
        name: "search_employees",
        description: "Search employees. Fill in only the fields the user's question asks for, and leave the rest out.",
        input_schema: { type: "object", properties: FIELDS, additionalProperties: false }
      }
    end

    def self.clean(raw)
      new.clean(raw)
    end

    def clean(raw)
      raw = {} unless raw.is_a?(Hash)
      filters = {}
      ignored = []

      raw.each do |key, value|
        field = key.to_s.to_sym
        next if field == :above_role_average && value == false # "false" just means not asked for

        cleaned = normalize(field, value) # nil for an unknown field as well as for an invalid value
        cleaned.nil? ? ignored << key.to_s : filters[field] = cleaned
      end

      Result.new(filters: filters, ignored: ignored)
    end

    private

    def normalize(field, value)
      case field
      when *DATA_FIELDS then stored_value(field, value)
      when :seniority then one_of(Employee::SENIORITIES, value)
      when :status then one_of(STATUSES, value)
      when :min_salary, :max_salary then positive_integer(value)
      when :above_role_average then true if value == true || value.to_s.downcase == "true"
      end
    end

    def one_of(allowed, value)
      candidate = value.to_s.strip.downcase
      candidate if allowed.include?(candidate)
    end

    def positive_integer(value)
      number = Integer(value, exception: false)
      number if number&.positive?
    end

    # The spelling stored in the database, or nil if no employee has that value. The column name comes from
    # DATA_FIELDS, never from the AI, and the AI's text is bound as a value.
    def stored_value(field, value)
      candidate = value.to_s.strip.downcase
      return if candidate.empty?

      Employee.where("LOWER(#{field}) = ?", candidate).pick(field)
    end
  end
end

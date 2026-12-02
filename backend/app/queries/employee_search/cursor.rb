class EmployeeSearch
  # An opaque "after this record" bookmark for keyset paging: which column the list is sorted by, in which
  # direction, and the sort value and id of the last record the client has seen. Clients treat it as a string.
  class Cursor
    class Invalid < StandardError; end

    DIRECTIONS = %w[asc desc].freeze

    attr_reader :column, :direction, :value, :id

    def self.encode(column:, direction:, value:, id:)
      Base64.urlsafe_encode64(JSON.generate([ column.to_s, direction.to_s, value, id ]), padding: false)
    end

    def self.decode(token)
      column, direction, value, id = JSON.parse(Base64.urlsafe_decode64(token.to_s))
      new(column: column, direction: direction, value: value, id: id)
    rescue ArgumentError, JSON::ParserError, TypeError
      raise Invalid, "cursor is not valid"
    end

    def initialize(column:, direction:, value:, id:)
      valid = column.is_a?(String) && DIRECTIONS.include?(direction) && id.is_a?(Integer) &&
              (value.is_a?(String) || value.is_a?(Integer))
      raise Invalid, "cursor is not valid" unless valid

      @column, @direction, @value, @id = column, direction, value, id
    end
  end
end

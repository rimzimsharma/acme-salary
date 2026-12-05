class EmployeeSearch
  FILTERS = %i[country department job_title seniority].freeze
  DEFAULT_PER_PAGE = 25
  MAX_PER_PAGE = 100
  SORTABLE = %w[full_name annual_salary hire_date country department seniority job_title].freeze

  Result = Struct.new(:records, :per_page, :total, :next_cursor, keyword_init: true)

  def initialize(params = {})
    @params = params.to_h.with_indifferent_access
  end

  def call
    matches = by_role_average(by_salary_range(by_text(by_filters(by_status(Employee.all)))))

    # Fetch one row more than a page: if it exists, there is a next page and we do not need a second query to know.
    window = ordered(after_cursor(matches)).limit(per_page + 1).to_a
    records = window.first(per_page)

    Result.new(
      records: records, per_page: per_page, total: matches.count,
      next_cursor: (cursor_for(records.last) if window.size > per_page)
    )
  end

  private

  # Case-insensitive substring match on name or email. LIKE wildcards in user
  # input are escaped so "100%" means a literal percent sign.
  def by_text(scope)
    q = @params[:q].to_s.strip
    return scope if q.empty?

    pattern = "%#{Employee.sanitize_sql_like(q.downcase)}%"
    scope.where("LOWER(full_name) LIKE :p ESCAPE '\\' OR LOWER(email) LIKE :p ESCAPE '\\'", p: pattern)
  end

  # Keyset paging: continue strictly after the record the cursor points at, in sort order.
  def after_cursor(scope)
    return scope if @params[:after].blank?

    cursor = Cursor.decode(@params[:after])
    unless cursor.column == sort_column && cursor.direction == sort_direction.to_s
      raise Cursor::Invalid, "cursor does not match the current sort"
    end

    # sort_column comes from the SORTABLE whitelist, so it is safe to put in the SQL text; the values are bound.
    operator = sort_direction == :asc ? ">" : "<"
    scope.where("(#{sort_column}, id) #{operator} (?, ?)", cursor.value, cursor.id)
  end

  def cursor_for(record)
    Cursor.encode(column: sort_column, direction: sort_direction, value: record[sort_column], id: record.id)
  end

  def sort_column
    SORTABLE.include?(@params[:sort].to_s) ? @params[:sort].to_s : "full_name"
  end

  def sort_direction
    @params[:dir].to_s.downcase == "desc" ? :desc : :asc
  end

  def per_page
    @per_page ||= begin
      requested = @params[:per_page].to_i
      requested.positive? ? [ requested, MAX_PER_PAGE ].min : DEFAULT_PER_PAGE
    end
  end

  # Only whitelisted columns reach ORDER BY. id breaks ties and runs in the same direction as the sort, because the
  # keyset condition compares (column, id) together and needs both ordered the same way.
  def ordered(scope)
    scope.order(sort_column => sort_direction, id: sort_direction)
  end

  def by_filters(scope)
    FILTERS.reduce(scope) do |relation, field|
      value = @params[field]
      value.present? ? relation.where(field => value) : relation
    end
  end

  def by_status(scope)
    case @params[:status]
    when "inactive" then scope.inactive
    when "all" then scope
    else scope.active
    end
  end

  # "Paid more than the average for their role". Peers share job title, country and currency (averaging rupees
  # with dollars would be meaningless) and are current staff. The subquery looks at all peers, not only the ones
  # left after other filters, so "senior" plus this option still compares against the whole role.
  def by_role_average(scope)
    return scope unless ActiveModel::Type::Boolean.new.cast(@params[:above_role_average])

    scope.where(<<~SQL.squish, true)
      employees.annual_salary > (
        SELECT AVG(peers.annual_salary) FROM employees AS peers
        WHERE peers.job_title = employees.job_title
          AND peers.country = employees.country
          AND peers.currency = employees.currency
          AND peers.active = ?
      )
    SQL
  end

  def by_salary_range(scope)
    min = @params[:min_salary]
    max = @params[:max_salary]
    scope = scope.where("annual_salary >= ?", min.to_i) if min.present?
    scope = scope.where("annual_salary <= ?", max.to_i) if max.present?
    scope
  end
end

require "test_helper"

class EmployeeSearchTest < ActiveSupport::TestCase
  def search(params = {})
    EmployeeSearch.new(params).call
  end

  # Follows next_cursor until the end and returns every id seen, in order.
  def walk(**params)
    ids = []
    cursor = nil
    loop do
      result = search(params.merge(after: cursor))
      ids.concat(result.records.map(&:id))
      cursor = result.next_cursor
      break if cursor.nil?
    end
    ids
  end

  test "shows only active employees by default" do
    active = create_employee
    create_employee.deactivate!
    assert_equal [ active ], search.records.to_a
  end

  test "status param switches between inactive and all" do
    active = create_employee
    left = create_employee.tap(&:deactivate!)
    assert_equal [ left ], search(status: "inactive").records.to_a
    assert_equal [ active, left ].sort_by(&:id), search(status: "all").records.sort_by(&:id)
  end

  test "filters by country, department, job title and seniority" do
    target = create_employee(country: "Japan", currency: "JPY", department: "Sales", job_title: "Sales Manager", seniority: "lead")
    create_employee(country: "India")
    create_employee(department: "HR")
    create_employee(job_title: "Recruiter")
    create_employee(seniority: "junior")
    assert_equal [ target ], search(country: "Japan").records.to_a
    assert_equal [ target ], search(department: "Sales").records.to_a
    assert_equal [ target ], search(job_title: "Sales Manager").records.to_a
    assert_equal [ target ], search(seniority: "lead").records.to_a
  end

  test "filters combine with AND and blank values are ignored" do
    match = create_employee(country: "India", seniority: "senior")
    create_employee(country: "India", seniority: "junior")
    create_employee(country: "Japan", currency: "JPY", seniority: "senior")
    assert_equal [ match ], search(country: "India", seniority: "senior", department: "").records.to_a
  end

  test "q matches name or email, case-insensitively, as a substring" do
    asha = create_employee(full_name: "Asha Rao", email: "asha.rao@acme.test")
    ravi = create_employee(full_name: "Ravi Menon", email: "r.menon@acme.test")
    assert_equal [ asha ], search(q: "ASHA").records.to_a
    assert_equal [ ravi ], search(q: "menon@").records.to_a
    assert_equal [ asha, ravi ].sort_by(&:id), search(q: "a").records.sort_by(&:id)
  end

  test "q treats % and _ literally rather than as wildcards" do
    create_employee(full_name: "Plain Name")
    literal = create_employee(full_name: "100% Real_Name", email: "pct@acme.test")
    assert_equal [ literal ], search(q: "100%").records.to_a
    assert_equal [ literal ], search(q: "l_N").records.to_a
  end

  test "sorts by full_name ascending by default" do
    b = create_employee(full_name: "Bela")
    a = create_employee(full_name: "Anil")
    assert_equal [ a, b ], search.records.to_a
  end

  test "sort and dir params reorder results" do
    low = create_employee(annual_salary: 1_000_000)
    high = create_employee(annual_salary: 3_000_000)
    assert_equal [ high, low ], search(sort: "annual_salary", dir: "desc").records.to_a
    assert_equal [ low, high ], search(sort: "annual_salary", dir: "asc").records.to_a
  end

  test "unknown sort column or direction falls back safely instead of reaching SQL" do
    a = create_employee(full_name: "Anil")
    b = create_employee(full_name: "Bela")
    assert_equal [ a, b ], search(sort: "email; DROP TABLE employees", dir: "sideways").records.to_a
    assert_equal 2, Employee.count
  end

  test "returns at most per_page records and reports the total number of matches" do
    7.times { |i| create_employee(full_name: format("Name %02d", i)) }
    result = search(per_page: 3)
    assert_equal [ "Name 00", "Name 01", "Name 02" ], result.records.map(&:full_name)
    assert_equal [ 3, 7 ], [ result.per_page, result.total ]
  end

  test "defaults to 25 per page" do
    assert_equal 25, search.per_page
  end

  test "the old page parameter is gone: it no longer skips records" do
    4.times { |i| create_employee(full_name: format("Name %02d", i)) }
    assert_equal [ "Name 00", "Name 01" ], search(per_page: 2, page: 2).records.map(&:full_name)
  end

  test "per_page is capped at 100 and bad values fall back to defaults" do
    assert_equal 100, search(per_page: 5_000).per_page
    assert_equal 25, search(per_page: "abc").per_page
    assert_equal 25, search(per_page: 0).per_page
  end

  test "a cursor pointing past the last record gives an empty page and no next cursor, not an error" do
    create_employee(full_name: "Anil")
    past_the_end = EmployeeSearch::Cursor.encode(column: "full_name", direction: :asc, value: "Zed", id: 0)
    result = search(after: past_the_end)
    assert_empty result.records
    assert_nil result.next_cursor
  end

  test "total counts all matches, not just the current page" do
    4.times { create_employee(country: "Japan", currency: "JPY") }
    create_employee
    assert_equal 4, search(country: "Japan", per_page: 2).total
  end

  test "people with the same value in the sort column keep a stable order (by id) so paging never repeats or skips" do
    first = create_employee(full_name: "Same Name")
    second = create_employee(full_name: "Same Name")
    third = create_employee(full_name: "Same Name")
    assert_equal [ first, second, third ], search.records.to_a
    assert_equal [ second ], search(per_page: 1, after: search(per_page: 1).next_cursor).records.to_a
  end

  test "filters employees by salary range" do
   create_employee(annual_salary: 20000)
  inside = create_employee(annual_salary: 78000)
  create_employee(annual_salary: 128000)

  result = search(min_salary: 50000, max_salary: 100000)

  assert_equal [ inside ], result.records.to_a
end

  test "above_role_average keeps only people paid more than the average of their job title" do
    create_employee(annual_salary: 1_000_000)
    create_employee(annual_salary: 2_000_000) # exactly the average, so not above it
    top = create_employee(annual_salary: 3_000_000)

    result = search(above_role_average: "true")

    assert_equal [ top ], result.records.to_a
  end

  test "above_role_average compares each person only with peers of the same job title, country and currency" do
    # Each pair below differs from the others in exactly one respect, so dropping any one of the three
    # peer conditions (job title, country, currency) changes the result.
    create_employee(annual_salary: 1_000_000)
    india_top = create_employee(annual_salary: 3_000_000)
    create_employee(country: "Germany", currency: "EUR", annual_salary: 50_000)
    germany_top = create_employee(country: "Germany", currency: "EUR", annual_salary: 150_000)
    create_employee(country: "France", currency: "EUR", annual_salary: 60_000)       # same currency as Germany
    france_top = create_employee(country: "France", currency: "EUR", annual_salary: 70_000)
    create_employee(currency: "USD", annual_salary: 100_000)                         # India, but paid in USD
    usd_top = create_employee(currency: "USD", annual_salary: 300_000)
    create_employee(job_title: "Designer", annual_salary: 9_000_000)                 # alone in the role

    result = search(above_role_average: "true")

    assert_equal [ india_top, germany_top, france_top, usd_top ], result.records.to_a
  end

  test "keyset paging: each page reports a cursor for the next one, and the last page reports none" do
    5.times { |i| create_employee(full_name: format("Name %02d", i)) }

    first = search(per_page: 2)
    assert_equal [ "Name 00", "Name 01" ], first.records.map(&:full_name)
    assert_not_nil first.next_cursor

    second = search(per_page: 2, after: first.next_cursor)
    assert_equal [ "Name 02", "Name 03" ], second.records.map(&:full_name)

    last = search(per_page: 2, after: second.next_cursor)
    assert_equal [ "Name 04" ], last.records.map(&:full_name)
    assert_nil last.next_cursor
  end

  test "a page that exactly fills per_page with nothing after it has no next cursor" do
    4.times { |i| create_employee(full_name: format("Name %02d", i)) }
    second = search(per_page: 2, after: search(per_page: 2).next_cursor)
    assert_equal 2, second.records.size
    assert_nil second.next_cursor
  end

  test "walking every page visits each record exactly once, for every sort column and direction" do
    countries = %w[India Japan India Canada India Japan Canada]
    7.times do |i|
      create_employee(
        full_name: "N#{i % 3}", country: countries[i], department: %w[Sales HR][i % 2], job_title: %w[A B C][i % 3],
        seniority: %w[junior mid][i % 2], annual_salary: 50_000 + (i % 3) * 1_000, hire_date: Date.new(2020, 1, 1) + (i % 2)
      )
    end

    EmployeeSearch::SORTABLE.each do |column|
      %w[asc desc].each do |dir|
        walked = walk(sort: column, dir: dir, per_page: 2)
        assert_equal Employee.active.count, walked.size, "#{column} #{dir}: wrong number of records"
        assert_equal walked.uniq, walked, "#{column} #{dir}: a record was repeated"
        assert_equal Employee.active.order(column => dir, id: dir).pluck(:id), walked, "#{column} #{dir}: wrong order"
      end
    end
  end

  test "a cursor from a different sort, or a garbage cursor, is rejected instead of giving wrong results" do
    3.times { |i| create_employee(full_name: "N#{i}") }
    cursor = search(per_page: 1).next_cursor # made for full_name ascending

    assert_raises(EmployeeSearch::Cursor::Invalid) { search(per_page: 1, after: cursor, sort: "annual_salary") }
    assert_raises(EmployeeSearch::Cursor::Invalid) { search(per_page: 1, after: cursor, dir: "desc") }
    assert_raises(EmployeeSearch::Cursor::Invalid) { search(after: "garbage") }
  end

  test "filters apply on every page, and total counts all matches rather than only those after the cursor" do
    5.times { |i| create_employee(full_name: "J#{i}", country: "Japan", currency: "JPY") }
    2.times { |i| create_employee(full_name: "I#{i}", country: "India") }

    first = search(country: "Japan", per_page: 2)
    second = search(country: "Japan", per_page: 2, after: first.next_cursor)

    assert_equal [ "J2", "J3" ], second.records.map(&:full_name)
    assert_equal [ 5, 5 ], [ first.total, second.total ]
  end

  # Keyset paging only pays off if the database can seek straight to the cursor in sort order. SQLite reports
  # "USE TEMP B-TREE FOR ORDER BY" when it has to sort the rows itself instead.
  test "the default list query is served from an index in sort order, not sorted on every request" do
    sql = Employee.active.where("(full_name, id) > (?, ?)", "Mia", 0).order(full_name: :asc, id: :asc).limit(26).to_sql
    plan = ActiveRecord::Base.connection.select_all("EXPLAIN QUERY PLAN #{sql}").map { |row| row["detail"] }

    assert_empty plan.grep(/TEMP B-TREE/), "rows are sorted per request: #{plan.join(' | ')}"
    assert_predicate plan.grep(/USING (COVERING )?INDEX/), :any?, "no index used: #{plan.join(' | ')}"
  end
end

require "test_helper"

class EmployeeSearchCursorTest < ActiveSupport::TestCase
  def encode(**overrides)
    EmployeeSearch::Cursor.encode(**{ column: "annual_salary", direction: :desc, value: 75_000, id: 12 }.merge(overrides))
  end

  test "a cursor round-trips the sort column, direction, value and id" do
    cursor = EmployeeSearch::Cursor.decode(encode)
    assert_equal [ "annual_salary", "desc", 75_000, 12 ], [ cursor.column, cursor.direction, cursor.value, cursor.id ]
  end

  test "string and date values round-trip too" do
    assert_equal "Asha Rao", EmployeeSearch::Cursor.decode(encode(column: "full_name", direction: :asc, value: "Asha Rao")).value
    assert_equal "2018-11-15", EmployeeSearch::Cursor.decode(encode(column: "hire_date", value: Date.new(2018, 11, 15))).value
  end

  test "the token is safe to put in a URL" do
    assert_match(/\A[A-Za-z0-9_-]+\z/, encode(value: "a/b+c=d???"))
  end

  test "anything that is not a well-formed cursor is rejected" do
    [
      "not a cursor", "", "!!!!",
      Base64.urlsafe_encode64("not json"),
      Base64.urlsafe_encode64("[1, 2]"),                                   # wrong shape
      Base64.urlsafe_encode64('["annual_salary", "sideways", 75000, 12]'), # unknown direction
      Base64.urlsafe_encode64('["annual_salary", "asc", null, 12]'),       # missing value
      Base64.urlsafe_encode64('["annual_salary", "asc", 75000, "12"]'),    # id must be a number
      Base64.urlsafe_encode64('["annual_salary", "asc", [1], 12]')         # value must be a plain scalar
    ].each do |token|
      assert_raises(EmployeeSearch::Cursor::Invalid, "#{token.inspect} should be rejected") { EmployeeSearch::Cursor.decode(token) }
    end
  end
end

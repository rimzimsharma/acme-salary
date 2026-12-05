require "test_helper"

class Chat::FilterSpecTest < ActiveSupport::TestCase
  def clean(raw)
    Chat::FilterSpec.clean(raw)
  end

  test "keeps allowed fields and reports the unknown ones it dropped" do
    result = clean("seniority" => "senior", "sql" => "DROP TABLE employees", "salary_raise" => 10)

    assert_equal({ seniority: "senior" }, result.filters)
    assert_equal %w[salary_raise sql], result.ignored.sort
  end

  test "accepts symbol keys and treats anything that is not a hash as empty" do
    assert_equal({ seniority: "lead" }, clean(seniority: "lead").filters)
    assert_equal({}, clean(nil).filters)
    assert_equal({}, clean("just a string").filters)
  end

  test "seniority and status must be one of the known values, ignoring case" do
    assert_equal({ seniority: "senior", status: "inactive" }, clean("seniority" => "SENIOR", "status" => "Inactive").filters)

    result = clean("seniority" => "wizard", "status" => "retired")
    assert_equal({}, result.filters)
    assert_equal %w[seniority status], result.ignored.sort
  end

  test "salary limits must be whole numbers above zero, and numeric strings are accepted" do
    assert_equal({ min_salary: 50_000, max_salary: 90_000 }, clean("min_salary" => "50000", "max_salary" => 90_000).filters)

    result = clean("min_salary" => "lots", "max_salary" => -5)
    assert_equal({}, result.filters)
    assert_equal %w[max_salary min_salary], result.ignored.sort

    assert_equal %w[min_salary], clean("min_salary" => 0).ignored
  end

  test "above_role_average is kept only when true, and false is quietly left out" do
    assert_equal({ above_role_average: true }, clean("above_role_average" => true).filters)

    result = clean("above_role_average" => false)
    assert_equal({}, result.filters)
    assert_empty result.ignored
  end

  test "country, department and job title must match real data, ignoring case, and are returned as stored" do
    create_employee(country: "India", department: "Engineering", job_title: "Software Engineer")

    result = clean("country" => " india ", "department" => "ENGINEERING", "job_title" => "software engineer")
    assert_equal({ country: "India", department: "Engineering", job_title: "Software Engineer" }, result.filters)

    unknown = clean("country" => "Narnia")
    assert_equal({}, unknown.filters)
    assert_equal %w[country], unknown.ignored
  end

  test "the form sent to the AI lists exactly the fields the validator accepts, with the allowed values" do
    schema = Chat::FilterSpec.tool_schema
    properties = schema[:input_schema][:properties]

    assert_equal Chat::FilterSpec::FIELDS.keys.sort, properties.keys.sort
    assert_equal Employee::SENIORITIES, properties[:seniority][:enum]
    assert_equal %w[active inactive all], properties[:status][:enum]
    assert properties.values.all? { |field| field[:description].present? }, "every field needs a description for the AI"
  end
end

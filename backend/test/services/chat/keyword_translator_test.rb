require "test_helper"

class Chat::KeywordTranslatorTest < ActiveSupport::TestCase
  setup do
    create_employee(country: "India", department: "Engineering", job_title: "Software Engineer")
    create_employee(country: "Germany", currency: "EUR", department: "Sales", job_title: "Sales Manager")
    create_employee(country: "Canada", currency: "CAD", department: "IT", job_title: "Support Specialist")
  end

  def ask(question)
    Chat::KeywordTranslator.new.call(question)
  end

  def filters_for(question)
    ask(question).filters
  end

  test "finds a country, department and job title that exist in the data, ignoring case" do
    assert_equal({ country: "India" }, filters_for("who works in INDIA?"))
    assert_equal({ department: "Engineering" }, filters_for("people in engineering"))
    assert_equal({ job_title: "Sales Manager" }, filters_for("show the sales manager"))
  end

  test "a word that belongs to a job title is not also read as a department, unless the department is named separately" do
    assert_equal({ job_title: "Sales Manager" }, filters_for("show the sales manager"))
    assert_equal({ job_title: "Sales Manager", department: "Sales" }, filters_for("sales managers in the Sales department"))
  end

  test "plural job titles are recognised" do
    assert_equal({ job_title: "Software Engineer" }, filters_for("all software engineers"))
  end

  test "a value that is not in the data is not used, and the question is not understood" do
    translation = ask("people in Narnia")

    assert_not translation.understood?
    assert_equal({}, translation.filters)
    assert_predicate translation.message, :present?
  end

  test "names are matched as whole words only" do
    assert_not ask("anyone in Indiana").understood?
    assert_not ask("meet at midnight").understood?
  end

  test "very short names such as IT must be typed in capitals so ordinary words do not trigger them" do
    assert_equal({ department: "IT" }, filters_for("who is in IT"))
    assert_not ask("show it to me").understood?
  end

  test "naming two values for one field cannot be expressed, so that field is dropped and reported" do
    translation = ask("senior people in India and Germany")

    assert_equal({ seniority: "senior" }, translation.filters)
    assert_equal %w[country], translation.ignored
  end

  test "seniority words are recognised, including plurals" do
    assert_equal({ seniority: "senior" }, filters_for("senior staff"))
    assert_equal({ seniority: "junior" }, filters_for("the juniors"))
    assert_equal({ seniority: "executive" }, filters_for("executives"))
  end

  test "former and inactive people mean status inactive, and 'including inactive' means all" do
    assert_equal({ status: "inactive", country: "India" }, filters_for("former employees in India"))
    assert_equal({ status: "all", country: "India" }, filters_for("India including inactive people"))
  end

  test "above, under and between turn plain numbers into salary limits" do
    assert_equal({ min_salary: 50_000 }, filters_for("earning above 50000"))
    assert_equal({ max_salary: 90_000 }, filters_for("earning less than 90,000"))
    assert_equal({ min_salary: 50_000, max_salary: 90_000 }, filters_for("between 50000 and 90000"))
  end

  test "salary shorthand k, m, lakh and crore is understood, and currency symbols are ignored" do
    assert_equal({ min_salary: 50_000 }, filters_for("over 50k"))
    assert_equal({ min_salary: 1_500_000 }, filters_for("more than $1.5m"))
    assert_equal({ min_salary: 2_000_000 }, filters_for("at least 20 lakh"))
    assert_equal({ min_salary: 2_000_000 }, filters_for("at least 20 lakhs"))
    assert_equal({ max_salary: 20_000_000 }, filters_for("at most ₹2 crore"))
  end

  test "small numbers that cannot be salaries are not used" do
    assert_not ask("hired over 5 years ago").understood?
  end

  test "'above average' asks for people paid more than the average for their role, not for a salary limit" do
    assert_equal({ above_role_average: true }, filters_for("who is paid above average"))
    assert_equal({ above_role_average: true }, filters_for("more than the average for their role"))
  end

  test "the example question from the brief is understood" do
    question = "Show me employees in India earning above the average salary for their role."

    assert_equal({ country: "India", above_role_average: true }, filters_for(question))
  end

  test "a question with nothing it can use is not understood and says what to try" do
    translation = ask("what is the weather like")

    assert_not translation.understood?
    assert_match(/country|department|seniority|salary/, translation.message)
  end

  test "an empty question is not understood" do
    assert_not ask("").understood?
    assert_not ask(nil).understood?
  end
end

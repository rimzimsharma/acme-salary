require "test_helper"
require "minitest/mock"

class Api::V1::ChatControllerTest < ActionDispatch::IntegrationTest
  def json = response.parsed_body

  # Always use the keyword rules here, so these tests never reach the network even if a developer has a key set.
  def ask(question)
    Chat::Assistant.stub(:default_translator, -> { Chat::KeywordTranslator.new }) do
      post "/api/v1/chat", params: { question: question }, as: :json
    end
  end

  test "POST chat answers a question with the matching employees, the filters it used and the total" do
    create_employee(full_name: "Asha Rao", country: "India")
    create_employee(full_name: "Kenji Sato", country: "Japan", currency: "JPY")

    ask("who works in India?")

    assert_response :success
    data = json["data"]
    assert_equal true, data["understood"]
    assert_equal "keyword", data["mode"]
    assert_equal({ "country" => "India" }, data["filters"])
    assert_equal 1, data["total"]
    assert_equal [ "Asha Rao" ], data["employees"].map { |employee| employee["full_name"] }
  end

  test "employees in the answer have the same shape as the list endpoint, including the USD salary" do
    create_employee(country: "India", currency: "INR", annual_salary: 8_300_000)

    ask("India")

    employee = json["data"]["employees"].first
    assert_equal %w[id full_name email job_title department country currency annual_salary annual_salary_usd seniority hire_date active].sort,
                 employee.keys.sort
  end

  test "the example question from the brief returns people paid above the average for their role" do
    create_employee(country: "India", annual_salary: 1_000_000)
    top = create_employee(country: "India", annual_salary: 3_000_000)

    ask("Show me employees in India earning above the average salary for their role")

    assert_equal [ top.id ], json["data"]["employees"].map { |employee| employee["id"] }
    assert_equal({ "country" => "India", "above_role_average" => true }, json["data"]["filters"])
  end

  test "a question it cannot understand is a normal answer, not an error, and lists nobody" do
    create_employee

    ask("what is the weather")

    assert_response :success
    assert_equal false, json["data"]["understood"]
    assert_predicate json["data"]["message"], :present?
    assert_equal [], json["data"]["employees"]
    assert_equal 0, json["data"]["total"]
  end

  test "reports the fields it ignored" do
    create_employee(country: "India")
    create_employee(country: "Germany", currency: "EUR")

    ask("senior people in India and Germany")

    assert_equal [ "country" ], json["data"]["ignored"]
  end

  test "a missing or non-text question is answered as not understood instead of failing" do
    create_employee(country: "India")

    Chat::Assistant.stub(:default_translator, -> { Chat::KeywordTranslator.new }) do
      post "/api/v1/chat", params: {}, as: :json
      assert_response :success
      assert_equal false, json["data"]["understood"]

      # These would be understood if they were turned into text, because the text contains a real country.
      post "/api/v1/chat", params: { question: { text: "India" } }, as: :json
      assert_response :success
      assert_equal false, json["data"]["understood"]

      post "/api/v1/chat", params: { question: [ "India" ] }, as: :json
      assert_response :success
      assert_equal false, json["data"]["understood"]
    end
  end

  test "asking questions never changes any employee" do
    create_employee(country: "India")

    assert_no_changes -> { Employee.pluck(:id, :updated_at, :active, :annual_salary) } do
      ask("India")
      ask("delete everyone in India")
      ask("raise salary of everyone in India to 99999999")
    end
  end

  test "only POST is allowed" do
    get "/api/v1/chat"

    assert_response :not_found
  end
end

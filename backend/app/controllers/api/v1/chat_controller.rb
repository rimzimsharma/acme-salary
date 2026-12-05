module Api
  module V1
    # The chat box's endpoint. Read-only: it turns a question into a search and returns the matches.
    class ChatController < ApplicationController
      def create
        answer = Chat::Assistant.new.ask(question)

        render json: {
          data: {
            understood: answer.understood?, mode: answer.mode, message: answer.message, notice: answer.notice,
            filters: answer.filters, ignored: answer.ignored, total: answer.total,
            employees: answer.employees.map { |employee| EmployeeSerializer.call(employee) }
          }
        }
      end

      private

      # Anything that is not plain text (a missing field, a nested object, a list) counts as an empty question.
      def question
        params[:question].is_a?(String) ? params[:question] : ""
      end
    end
  end
end

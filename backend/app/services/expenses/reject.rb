module Expenses
  class Reject
    def initialize(expense:, actor:, comment: nil)
      @expense = expense
      @actor   = actor
      @comment = comment
    end

    def call
      return failure('Expense is deleted') if @expense.deleted?
      return failure('Only a submitted expense can be rejected') unless @expense.submitted?
      unless @expense.eligible_reviewer?(@actor)
        return failure('You are not authorized to review this expense', status: :forbidden)
      end
      return failure('A comment is required to reject an expense') if @comment.blank?

      ActiveRecord::Base.transaction do
        @expense.update!(status: :rejected)
        ExpenseEvent.create!(
          expense: @expense, actor: @actor,
          from_state: 'submitted', to_state: 'rejected',
          action: 'reject', comment: @comment
        )
        Notification.create!(
          user: @expense.user, expense: @expense,
          event_type: 'rejected',
          message: "Your expense \"#{@expense.title}\" was rejected."
        )
      end

      ServiceResult.success(@expense.reload)
    rescue ActiveRecord::RecordInvalid => e
      failure(e.record.errors.full_messages)
    end

    private

    def failure(message, status: :unprocessable_entity)
      ServiceResult.failure(message, status: status)
    end
  end
end
module Expenses
  class Approve
    def initialize(expense:, actor:, comment: nil)
      @expense = expense
      @actor   = actor
      @comment = comment
    end

    def call
      return failure('Expense is deleted') if @expense.deleted?
      return failure('Only a submitted expense can be approved') unless @expense.submitted?
      unless @expense.eligible_reviewer?(@actor)
        return failure('You are not authorized to review this expense', status: :forbidden)
      end

      ActiveRecord::Base.transaction do
        @expense.update!(status: :approved)
        ExpenseEvent.create!(
          expense: @expense, actor: @actor,
          from_state: 'submitted', to_state: 'approved',
          action: 'approve', comment: @comment
        )
        Notification.create!(
          user: @expense.user, expense: @expense,
          event_type: 'approved',
          message: "Your expense \"#{@expense.title}\" was approved."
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
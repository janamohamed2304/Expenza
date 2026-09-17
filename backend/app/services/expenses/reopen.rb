module Expenses
  class Reopen
    def initialize(expense:, actor:)
      @expense = expense
      @actor   = actor
    end

    def call
      return failure('Expense is deleted') if @expense.deleted?
      return failure('Only the owner can reopen this expense', status: :forbidden) unless @expense.user_id == @actor.id
      return failure('Only a rejected expense can be reopened') unless @expense.rejected?

      ActiveRecord::Base.transaction do
        @expense.update!(status: :draft, submitted_at: nil)
        ExpenseEvent.create!(
          expense: @expense, actor: @actor,
          from_state: 'rejected', to_state: 'draft',
          action: 'reopen'
        )
        Notification.create!(
          user: @expense.user, expense: @expense,
          event_type: 'draft',
          message: "Your expense \"#{@expense.title}\" was reopened as a draft."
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
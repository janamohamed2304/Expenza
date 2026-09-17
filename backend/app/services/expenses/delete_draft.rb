module Expenses
  class DeleteDraft
    def initialize(expense:, actor:)
      @expense = expense
      @actor   = actor
    end

    def call
      unless @expense.deletable_by?(@actor)
        return failure('Only the owner can delete their own draft', status: :forbidden)
      end

      deleted_at = Time.current

      ActiveRecord::Base.transaction do
        @expense.update_columns(deleted_at: deleted_at, updated_at: deleted_at)
        ExpenseEvent.create!(
          expense: @expense, actor: @actor,
          from_state: 'draft', to_state: 'deleted',
          action: 'delete', created_at: deleted_at
        )
      end

      ServiceResult.success(@expense.reload)
    end

    private

    def failure(message, status: :unprocessable_entity)
      ServiceResult.failure(message, status: status)
    end
  end
end
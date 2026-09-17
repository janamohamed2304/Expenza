module Expenses
  class Submit
    def initialize(expense:, actor:)
      @expense = expense
      @actor   = actor
    end

    def call
      return failure('Expense is deleted') if @expense.deleted?
      return failure('Only the owner can submit this expense', status: :forbidden) unless @expense.user_id == @actor.id
      return failure('Only a draft expense can be submitted') unless @expense.draft?

      submitted_at     = Time.current
      earliest_allowed = submitted_at.to_date - Expense::MAX_BACKDATE_DAYS.days

      if @expense.spent_on < earliest_allowed
        return failure("spent_on cannot be more than #{Expense::MAX_BACKDATE_DAYS} days before submission")
      end

      auto_approved = @expense.category.auto_approves?(@expense.amount)
      final_status  = auto_approved ? 'approved' : 'submitted'

      ActiveRecord::Base.transaction do
        @expense.update!(status: final_status, submitted_at: submitted_at)

        ExpenseEvent.create!(
          expense: @expense, actor: @actor,
          from_state: 'draft', to_state: 'submitted',
          action: 'submit', created_at: submitted_at
        )

        if auto_approved
          ExpenseEvent.create!(
            expense: @expense, actor: nil,
            from_state: 'submitted', to_state: 'approved',
            action: 'auto_approve',
            comment: 'Amount within the category auto-approve limit.',
            created_at: submitted_at
          )
        end

        notify_owner(final_status)
      end

      ServiceResult.success(@expense.reload)
    rescue ActiveRecord::RecordInvalid => e
      failure(e.record.errors.full_messages)
    end

    private

    def notify_owner(status)
      Notification.create!(
        user: @expense.user, expense: @expense,
        event_type: status,
        message: "Your expense \"#{@expense.title}\" is now #{status}."
      )
    end

    def failure(message, status: :unprocessable_entity)
      ServiceResult.failure(message, status: status)
    end
  end
end
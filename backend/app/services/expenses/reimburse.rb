module Expenses
  class Reimburse
    def initialize(expense:, actor:, payment_reference: nil)
      @expense           = expense
      @actor             = actor
      @payment_reference = payment_reference
    end

    def call
      return failure('Expense is deleted') if @expense.deleted?
      return failure('Only an admin can reimburse an expense', status: :forbidden) unless @actor.admin?
      return failure('Only an approved expense can be reimbursed') unless @expense.approved?
      return failure('A payment reference is required to reimburse an expense') if @payment_reference.blank?

      ActiveRecord::Base.transaction do
        @expense.update!(status: :reimbursed, payment_reference: @payment_reference)
        ExpenseEvent.create!(
          expense: @expense, actor: @actor,
          from_state: 'approved', to_state: 'reimbursed',
          action: 'reimburse', comment: "Payment reference: #{@payment_reference}"
        )
        Notification.create!(
          user: @expense.user, expense: @expense,
          event_type: 'reimbursed',
          message: "Your expense \"#{@expense.title}\" was reimbursed."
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
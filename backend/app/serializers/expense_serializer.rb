class ExpenseSerializer
  def initialize(expense, include_history: false)
    @expense = expense
    @include_history = include_history
  end

  def as_json(*)
    data = {
      id: expense.id,
      title: expense.title,
      description: expense.description,
      amount: expense.amount.to_s,
      spent_on: expense.spent_on.iso8601,
      status: expense.status,
      category: { id: expense.category_id, name: expense.category.name },
      user: { id: expense.user_id, name: expense.user.name },
      submitted_at: expense.submitted_at&.iso8601,
      payment_reference: expense.payment_reference,
      created_at: expense.created_at.iso8601,
      updated_at: expense.updated_at.iso8601
    }

    data[:history] = expense.expense_events.map { |e| ExpenseEventSerializer.new(e).as_json } if @include_history
    data
  end

  private

  attr_reader :expense
end
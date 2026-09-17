module Api
  module V1
    class ExpensesController < ApplicationController
      before_action :set_expense, only: %i[show update destroy submit approve reject reopen reimburse]

      # GET /api/v1/expenses
      def index
        base = if params[:scope] == "all" && current_user.admin?
                Expense.kept
              else
                Expense.kept.where(user_id: current_user.id)
              end

        expenses = base
                  .with_status(params[:status])
                  .with_category(params[:category_id])
                  .spent_from(params[:from])
                  .spent_until(params[:to])
        expenses = apply_sort(expenses)
        expenses = expenses.page(params[:page]).per(params[:per_page] || 20)

        render json: {
          expenses: expenses.map { |e| ExpenseSerializer.new(e).as_json },
          meta: pagination_meta(expenses)
        }
      end

      # GET /api/v1/expenses/review_queue
      def review_queue
        expenses = Expense.review_queue_for(current_user).page(params[:page]).per(params[:per_page] || 20)

        render json: {
          expenses: expenses.map { |e| ExpenseSerializer.new(e).as_json },
          meta: pagination_meta(expenses)
        }
      end

      # GET /api/v1/expenses/:id
      def show
        render json: ExpenseSerializer.new(@expense, include_history: true).as_json
      end

      # POST /api/v1/expenses
      def create
        expense = current_user.expenses.new(expense_params)

        if expense.save
          render json: ExpenseSerializer.new(expense).as_json, status: :created
        else
          render json: { errors: expense.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # PATCH /api/v1/expenses/:id
      def update
        unless @expense.editable_by?(current_user)
          return render json: { error: 'Only the owner can edit this expense, and only while in draft' },
                        status: :forbidden
        end

        if @expense.update(expense_params)
          render json: ExpenseSerializer.new(@expense).as_json
        else
          render json: { errors: @expense.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # DELETE /api/v1/expenses/:id
      def destroy
        result = Expenses::DeleteDraft.new(expense: @expense, actor: current_user).call
        return render_service_error(result) if result.failure?

        head :no_content
      end

      # PATCH /api/v1/expenses/:id/submit
      def submit
        result = Expenses::Submit.new(expense: @expense, actor: current_user).call
        respond_to_result(result)
      end

      # PATCH /api/v1/expenses/:id/approve
      def approve
        result = Expenses::Approve.new(expense: @expense, actor: current_user, comment: params[:comment]).call
        respond_to_result(result)
      end

      # PATCH /api/v1/expenses/:id/reject
      def reject
        result = Expenses::Reject.new(expense: @expense, actor: current_user, comment: params[:comment]).call
        respond_to_result(result)
      end

      # PATCH /api/v1/expenses/:id/reopen
      def reopen
        result = Expenses::Reopen.new(expense: @expense, actor: current_user).call
        respond_to_result(result)
      end

      # PATCH /api/v1/expenses/:id/reimburse
      def reimburse
        result = Expenses::Reimburse.new(
          expense: @expense, actor: current_user, payment_reference: params[:payment_reference]
        ).call
        respond_to_result(result)
      end

      private

      # Deliberately scoped through visible_to rather than Expense.find, so a
      # user who can't see an expense gets the same 404 as one that doesn't
      # exist — no leaking of IDs outside a user's visibility.
      def set_expense
        @expense = Expense.visible_to(current_user).find(params[:id])
      end

      def expense_params
        params.require(:expense).permit(:title, :description, :amount, :category_id, :spent_on)
      end

      def apply_sort(scope)
        column = params[:sort_by] == 'amount' ? :amount : :spent_on
        direction = params[:sort_dir] == 'asc' ? :asc : :desc
        scope.order(column => direction)
      end

      def pagination_meta(paginated)
        {
          current_page: paginated.current_page,
          total_pages: paginated.total_pages,
          total_count: paginated.total_count,
          per_page: paginated.limit_value
        }
      end

      def respond_to_result(result)
        if result.success?
          render json: ExpenseSerializer.new(result.object, include_history: true).as_json, status: result.status
        else
          render_service_error(result)
        end
      end

      def render_service_error(result)
        render json: { error: result.errors.first, errors: result.errors }, status: result.status
      end
    end
  end
end
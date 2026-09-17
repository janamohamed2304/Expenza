module Api
  module V1
    class CategoriesController < ApplicationController
      before_action(only: %i[create update]) { require_role!(:admin) }
      before_action :set_category, only: %i[update]

      # GET /api/v1/categories
      # Intentionally NOT admin-gated: every role needs this to populate the
      # category picker on the expense form (spec §3.4). Includes inactive
      # categories too, so a manager reviewing an old expense or an admin
      # managing categories can still see them; the frontend filters to
      # active-only where it matters (creating a new expense).
      def index
        categories = Category.order(:name)
        render json: categories.map { |c| CategorySerializer.new(c).as_json }
      end

      # POST /api/v1/categories
      def create
        category = Category.new(category_params_for_create)

        if category.save
          render json: CategorySerializer.new(category).as_json, status: :created
        else
          render json: { errors: category.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # PATCH /api/v1/categories/:id
      # Deliberately no destroy action: a category with any expenses can't be
      # deleted (Category has_many :expenses, dependent: :restrict_with_error)
      # — deactivate it instead, per the README's assumptions log.
      def update
        if @category.update(category_params_for_update)
          render json: CategorySerializer.new(@category).as_json
        else
          render json: { errors: @category.errors.full_messages }, status: :unprocessable_entity
        end
      end

      private

      def set_category
        @category = Category.find(params[:id])
      end

      # auto_approve_limit defaults to 0 ("never auto-approves") if omitted,
      # rather than failing the presence validation on a reasonable default.
      def category_params_for_create
        permitted = params.require(:category).permit(:name, :auto_approve_limit, :active)
        permitted[:auto_approve_limit] ||= 0
        permitted
      end

      def category_params_for_update
        params.require(:category).permit(:name, :auto_approve_limit, :active)
      end
    end
  end
end

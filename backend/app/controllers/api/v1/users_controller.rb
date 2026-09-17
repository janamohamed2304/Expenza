module Api
  module V1
    class UsersController < ApplicationController
      before_action(only: %i[index create update deactivate]) { require_role!(:admin) }
      before_action :set_user, only: %i[update deactivate]

      # GET /api/v1/me
      def me
        render json: UserSerializer.new(current_user).as_json, status: :ok
      end

      # GET /api/v1/users
      def index
        users = User.order(:name)
        render json: users.map { |u| UserSerializer.new(u).as_json }
      end

      # POST /api/v1/users
      # Users are created by an admin only — there is no public sign-up
      # (spec §3.1). has_secure_password already validates password presence
      # and User validates the rest (email format/uniqueness, role, etc).
      def create
        user = User.new(create_params)

        if user.save
          render json: UserSerializer.new(user).as_json, status: :created
        else
          render json: { errors: user.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # PATCH /api/v1/users/:id
      # General-purpose update (name, email, role, team, password reset).
      # Deliberately excludes `active` — deactivation goes through the
      # dedicated endpoint below so it's an explicit, auditable action rather
      # than a side effect of an unrelated profile edit.
      def update
        if @user.update(update_params)
          render json: UserSerializer.new(@user).as_json
        else
          render json: { errors: @user.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # PATCH /api/v1/users/:id/deactivate
      # Users are deactivated, never deleted (spec §3.3). Authenticatable
      # already checks `active?` on every request and Auth#refresh checks it
      # again, so this cuts the user off immediately — see README §12.16.
      def deactivate
        @user.deactivate!
        render json: UserSerializer.new(@user).as_json
      end

      private

      def set_user
        @user = User.find(params[:id])
      end

      def create_params
        params.require(:user).permit(:name, :email, :password, :role, :team_id)
      end

      def update_params
        params.require(:user).permit(:name, :email, :password, :role, :team_id)
      end
    end
  end
end
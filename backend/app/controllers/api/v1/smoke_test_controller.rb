module Api
  module V1
    class SmokeTestController < ApplicationController
      def anyone
        render json: { message: "Hello #{current_user.name}, any signed-in user can see this." }
      end

      def manager_or_admin
        require_role!(:manager, :admin)
        render json: { message: "Hello #{current_user.name}, you're a manager or admin." }
      end

      def admin_only
        require_role!(:admin)
        render json: { message: "Hello #{current_user.name}, you're an admin." }
      end
    end
  end
end
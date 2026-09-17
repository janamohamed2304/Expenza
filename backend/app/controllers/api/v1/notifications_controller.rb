module Api
  module V1
    class NotificationsController < ApplicationController
      before_action :set_notification, only: %i[mark_as_read]

      # GET /api/v1/notifications
      def index
        notifications = current_user.notifications
                                     .includes(:expense)
                                     .recent
                                     .page(params[:page])
                                     .per(params[:per_page] || 20)

        render json: {
          notifications: notifications.map { |n| NotificationSerializer.new(n).as_json },
          unread_count: current_user.notifications.unread.count,
          meta: pagination_meta(notifications)
        }
      end

      # GET /api/v1/notifications/unread_count
      def unread_count
        render json: { unread_count: current_user.notifications.unread.count }
      end

      # PATCH /api/v1/notifications/:id/mark_as_read
      def mark_as_read
        @notification.mark_as_read!
        render json: NotificationSerializer.new(@notification).as_json
      end

      # PATCH /api/v1/notifications/mark_all_as_read
      def mark_all_as_read
        current_user.notifications.unread.update_all(read_at: Time.current)
        render json: { unread_count: 0 }
      end

      private

      # Scoping through current_user.notifications means a stranger's id
      # 404s via RecordNotFound instead of ever being reachable — same
      # no-leakage pattern as Expense.visible_to in §13.8.
      def set_notification
        @notification = current_user.notifications.find(params[:id])
      end

      def pagination_meta(paginated)
        {
          current_page: paginated.current_page,
          total_pages: paginated.total_pages,
          total_count: paginated.total_count,
          per_page: paginated.limit_value
        }
      end
    end
  end
end
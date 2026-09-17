class NotificationSerializer
  def initialize(notification)
    @notification = notification
  end

  def as_json(*)
    {
      id: notification.id,
      expense_id: notification.expense_id,
      expense_title: notification.expense.title,
      event_type: notification.event_type,
      message: notification.message,
      read: notification.read?,
      created_at: notification.created_at.iso8601
    }
  end

  private

  attr_reader :notification
end
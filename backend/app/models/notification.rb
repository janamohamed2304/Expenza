class Notification < ApplicationRecord
  belongs_to :user
  belongs_to :expense

  validates :event_type, presence: true
  validates :message,    presence: true

  scope :unread, -> { where(read_at: nil) }
  scope :recent, -> { order(created_at: :desc) }

  def read?
    read_at.present?
  end

  def mark_as_read!
    update!(read_at: Time.current) unless read?
  end
end
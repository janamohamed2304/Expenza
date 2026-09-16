class Category < ApplicationRecord
  has_many :expenses, dependent: :restrict_with_error

  validates :name, presence: true,
                   length: { maximum: 80 },
                   uniqueness: { case_sensitive: false }
  validates :auto_approve_limit,
            presence: true,
            numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 100_000 }

  before_save :normalize_name

  scope :active, -> { where(active: true) }

  def auto_approves?(amount)
    auto_approve_limit.positive? && amount <= auto_approve_limit
  end

  private

  def normalize_name
    self.name = name.to_s.strip
  end
end
class User < ApplicationRecord
  has_secure_password

  enum :role, { employee: 0, manager: 1, admin: 2 }

  belongs_to :team, optional: true

  has_many :managed_teams,
           class_name: 'Team',
           foreign_key: :manager_id,
           dependent: :restrict_with_error

  has_many :expenses,      dependent: :restrict_with_error
  has_many :notifications, dependent: :destroy

  validates :name, presence: true, length: { maximum: 120 }

  validates :email,
            presence: true,
            format: { with: URI::MailTo::EMAIL_REGEXP },
            uniqueness: { case_sensitive: false }

  validates :password, length: { minimum: 8 }, allow_nil: true
  validates :role, presence: true

  before_save :normalize_email

  scope :active,   -> { where(active: true) }
  scope :inactive, -> { where(active: false) }

  def deactivate!
    update!(active: false)
  end

  def reviewer_role?
    manager? || admin?
  end

  private

  def normalize_email
    self.email = email.to_s.downcase.strip
  end
end
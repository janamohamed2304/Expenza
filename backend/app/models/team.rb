class Team < ApplicationRecord
  belongs_to :manager, class_name: 'User'

  has_many :members,
           class_name: 'User',
           foreign_key: :team_id,
           dependent: :nullify

  validates :name,
            presence: true,
            uniqueness: { case_sensitive: false }

  validate :manager_must_have_manager_role
  validate :manager_must_be_active, on: :create

  private

  def manager_must_have_manager_role
    return if manager.nil?

    unless manager.manager?
      errors.add(:manager, 'must be a user with the manager role')
    end
  end

  def manager_must_be_active
    return if manager.nil?

    unless manager.active?
      errors.add(:manager, 'must be an active user')
    end
  end
end
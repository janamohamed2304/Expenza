class Expense < ApplicationRecord
  MAX_AMOUNT        = 100_000
  MAX_BACKDATE_DAYS = 90

  TRANSITIONS = {
    'draft'      => %w[submitted],
    'submitted'  => %w[approved rejected],
    'approved'   => %w[reimbursed],
    'rejected'   => %w[draft],
    'reimbursed' => []
  }.freeze

  enum :status, {
    draft: 0,
    submitted: 1,
    approved: 2,
    rejected: 3,
    reimbursed: 4
  }

  belongs_to :user
  belongs_to :category

  # Never cascaded: expenses are soft-deleted, so this association is a
  # guard against an accidental destroy, not a normal code path.
  has_many :expense_events,
           -> { order(created_at: :asc) },
           dependent: :restrict_with_error

  has_many :notifications, dependent: :restrict_with_error

  validates :title, presence: true, length: { maximum: 140 }
  validates :description, length: { maximum: 2000 }, allow_blank: true
  validates :amount,
            presence: true,
            numericality: { greater_than: 0, less_than_or_equal_to: MAX_AMOUNT }
  validates :spent_on, presence: true

  validate :spent_on_not_in_future
  validate :category_must_be_active, on: :create
  validate :category_must_be_active_if_changed, on: :update

  # Soft deletion
  scope :kept,    -> { where(deleted_at: nil) }
  scope :deleted, -> { where.not(deleted_at: nil) }

  # Filtering
  scope :with_status,   ->(status) { where(status: status) if status.present? }
  scope :with_category, ->(id)     { where(category_id: id) if id.present? }
  scope :spent_from,    ->(date)   { where(spent_on: date..) if date.present? }
  scope :spent_until,   ->(date)   { where(spent_on: ..date) if date.present? }

  scope :awaiting_review, -> { kept.where(status: :submitted) }

  # Visibility already excludes deleted expenses, so no caller has to
  # remember to chain .kept.
  def self.visible_to(user)
    base = kept

    return base if user.admin?

    if user.manager?
      managed_team_ids = user.managed_teams.select(:id)
      member_ids       = User.where(team_id: managed_team_ids).select(:id)

      base.where(user_id: member_ids).or(base.where(user_id: user.id))
    else
      base.where(user_id: user.id)
    end
  end

  def deleted?
    deleted_at.present?
  end

  def editable_by?(actor)
    !deleted? && draft? && user_id == actor.id
  end

  # A draft can always be deleted by its owner, whether or not it
  # carries history from a previous review cycle.
  def deletable_by?(actor)
    editable_by?(actor)
  end

  def can_transition_to?(next_state)
    return false if deleted?

    TRANSITIONS.fetch(status, []).include?(next_state.to_s)
  end

  # Who is allowed to approve/reject THIS expense.
  # An employee's expense is reviewed by their team's manager.
  # A manager's or admin's own expense is reviewed by any other admin.
  # Nobody can review their own expense.
  def eligible_reviewer?(actor)
    return false if actor.id == user_id

    case user.role
    when 'employee'
      actor.manager? &&
        user.team_id.present? &&
        user.team.manager_id == actor.id
    when 'manager', 'admin'
      actor.admin?
    else
      false
    end
  end

  private

  def spent_on_not_in_future
    return if spent_on.blank?

    errors.add(:spent_on, 'cannot be in the future') if spent_on > Date.current
  end

  def category_must_be_active
    return if category.blank?

    errors.add(:category, 'is not active') unless category.active?
  end

  def category_must_be_active_if_changed
    return if category.blank? || !category_id_changed?

    errors.add(:category, 'is not active') unless category.active?
  end


  def self.review_queue_for(user)
    base = awaiting_review

    if user.admin?
      owner_ids = User.where(role: %i[manager admin])
                      .where.not(id: user.id)
                      .select(:id)

      base.where(user_id: owner_ids)
    elsif user.manager?
      managed_team_ids = user.managed_teams.select(:id)
      owner_ids = User.where(team_id: managed_team_ids)
                      .where.not(id: user.id)
                      .select(:id)

      base.where(user_id: owner_ids)
    else
      none
    end
  end
end
class ExpenseEvent < ApplicationRecord
  SYSTEM_ACTOR_LABEL = 'system'.freeze

  belongs_to :expense
  belongs_to :actor,
             class_name: 'User',
             optional: true

  validates :to_state, presence: true
  validates :action,   presence: true


  def readonly?
    persisted?
  end

  before_destroy :prevent_destroy

  def actor_label
    actor&.name || SYSTEM_ACTOR_LABEL
  end

  def system?
    actor_id.nil?
  end

  private

  def prevent_destroy
    throw(:abort)
  end
end
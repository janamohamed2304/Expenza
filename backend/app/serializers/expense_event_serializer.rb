class ExpenseEventSerializer
  def initialize(event)
    @event = event
  end

  def as_json(*)
    {
      id: event.id,
      from_state: event.from_state,
      to_state: event.to_state,
      action: event.action,
      comment: event.comment,
      actor: event.system? ? 'system' : { id: event.actor.id, name: event.actor.name },
      created_at: event.created_at.iso8601
    }
  end

  private

  attr_reader :event
end
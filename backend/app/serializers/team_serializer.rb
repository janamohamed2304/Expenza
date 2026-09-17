class TeamSerializer
  def initialize(team)
    @team = team
  end

  def as_json(*)
    {
      id: team.id,
      name: team.name,
      manager: { id: team.manager_id, name: team.manager&.name },
      member_ids: team.members.pluck(:id)
    }
  end

  private

  attr_reader :team
end

class UserSerializer
  def initialize(user)
    @user = user
  end

  def as_json(*)
    {
      id: user.id,
      name: user.name,
      email: user.email,
      role: user.role,
      active: user.active,
      team_id: user.team_id,
      managed_team_ids: user.managed_teams.pluck(:id)
    }
  end

  private

  attr_reader :user
end
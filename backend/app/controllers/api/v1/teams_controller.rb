module Api
  module V1
    class TeamsController < ApplicationController
      before_action { require_role!(:admin) }
      before_action :set_team, only: %i[update]

      # GET /api/v1/teams
      def index
        teams = Team.includes(:manager).order(:name)
        render json: teams.map { |t| TeamSerializer.new(t).as_json }
      end

      # POST /api/v1/teams
      # Model validations enforce: unique name (case-insensitive), manager
      # must have the manager role, manager must be active (Team, §5).
      def create
        team = Team.new(team_params)

        if team.save
          render json: TeamSerializer.new(team).as_json, status: :created
        else
          render json: { errors: team.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # PATCH /api/v1/teams/:id
      def update
        if @team.update(team_params)
          render json: TeamSerializer.new(@team).as_json
        else
          render json: { errors: @team.errors.full_messages }, status: :unprocessable_entity
        end
      end

      private

      def set_team
        @team = Team.find(params[:id])
      end

      def team_params
        params.require(:team).permit(:name, :manager_id)
      end
    end
  end
end

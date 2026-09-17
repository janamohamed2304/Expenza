module Authorizable
  extend ActiveSupport::Concern

  class AuthorizationError < StandardError; end

  included do
    rescue_from Authorizable::AuthorizationError, with: :render_forbidden
  end

  def require_role!(*roles)
    return if roles.map(&:to_s).include?(current_user.role)

    raise AuthorizationError, "This action requires one of: #{roles.join(', ')}"
  end

  private

  def render_forbidden(error)
    render json: { error: error.message }, status: :forbidden
  end
end
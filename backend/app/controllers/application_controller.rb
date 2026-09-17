class ApplicationController < ActionController::API
  include ActionController::Cookies
  include Authenticatable
  include Authorizable

  before_action :authenticate_user!

  rescue_from ActiveRecord::RecordNotFound, with: :render_not_found

  private

  def render_not_found
    render json: { error: 'Not found' }, status: :not_found
  end
end
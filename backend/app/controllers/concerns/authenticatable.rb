module Authenticatable
  extend ActiveSupport::Concern

  class AuthenticationError < StandardError; end

  included do
    rescue_from Authenticatable::AuthenticationError, with: :render_unauthorized
  end

  def authenticate_user!
    token   = extract_token
    payload = decode_and_verify(token)

    user = User.find_by(id: payload[:sub])
    raise AuthenticationError, 'User not found' if user.nil?
    raise AuthenticationError, 'Account is deactivated' unless user.active?

    @current_user = user
  end

  def current_user
    @current_user
  end

  private

  def extract_token
    header = request.headers['Authorization']
    raise AuthenticationError, 'Missing Authorization header' if header.blank?

    scheme, token = header.split(' ', 2)
    raise AuthenticationError, 'Malformed Authorization header' unless scheme == 'Bearer' && token.present?

    token
  end

  def decode_and_verify(token)
    payload = JsonWebToken.decode(token)
    raise AuthenticationError, 'Token has been revoked' if RevokedToken.revoked?(payload[:jti])

    payload
  rescue JsonWebToken::DecodeError => e
    raise AuthenticationError, e.message
  end

  def render_unauthorized(error)
    render json: { error: error.message }, status: :unauthorized
  end
end
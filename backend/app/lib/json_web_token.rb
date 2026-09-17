class JsonWebToken
  ALGORITHM = 'HS256'.freeze
  TTL       = 30.minutes

  class DecodeError < StandardError; end

  def self.secret
    Rails.application.credentials.dig(:jwt_secret) ||
      ENV.fetch('JWT_SECRET', 'expenseflow-dev-secret-change-me')
  end

  def self.encode(user_id:)
    jti = SecureRandom.uuid
    exp = TTL.from_now.to_i

    payload = { sub: user_id, jti: jti, exp: exp, iat: Time.current.to_i }
    token = JWT.encode(payload, secret, ALGORITHM)

    [token, jti, Time.at(exp)]
  end

  def self.decode(token)
    decoded = JWT.decode(token, secret, true, algorithm: ALGORITHM).first
    ActiveSupport::HashWithIndifferentAccess.new(decoded)
  rescue JWT::ExpiredSignature, JWT::DecodeError, JWT::VerificationError
    raise DecodeError, 'Invalid or expired token'
  end
end
module Api
  module V1
    class AuthController < ApplicationController
      REFRESH_COOKIE = 'expenseflow_refresh_token'.freeze

      skip_before_action :authenticate_user!, only: %i[login refresh]

      # POST /api/v1/auth/login
      def login
        user = User.find_by(email: params[:email].to_s.downcase.strip)

        unless user&.authenticate(params[:password])
          return render json: { error: 'Invalid email or password' }, status: :unauthorized
        end

        unless user.active?
          return render json: { error: 'This account has been deactivated' }, status: :unauthorized
        end

        issue_session(user)
      end

      # POST /api/v1/auth/refresh
      def refresh
        raw = cookies[REFRESH_COOKIE]
        return invalid_refresh! if raw.blank?

        token = RefreshToken.find_by(
          token_digest: RefreshToken.digest(raw)
        )

        return invalid_refresh! if token.nil?

        if token.revoked?
          RefreshToken.active
            .where(user_id: token.user_id)
            .find_each(&:revoke!)

          return invalid_refresh!(
            reason: 'Token reuse detected; all sessions revoked'
          )
        end

        return invalid_refresh! if token.expired?

        user = token.user

        unless user.active?
          return render json: {
            error: 'This account has been deactivated'
          }, status: :unauthorized
        end

        new_raw, _new_token = token.rotate!
        set_refresh_cookie(new_raw)

        access_token, _jti, expires_at =
          JsonWebToken.encode(user_id: user.id)

        render json: {
          access_token: access_token,
          expires_at: expires_at.iso8601
        }, status: :ok
      end

      # DELETE /api/v1/auth/logout
      def logout
        payload = JsonWebToken.decode(bearer_token)

        RevokedToken.find_or_create_by!(jti: payload[:jti]) do |rt|
          rt.expires_at = Time.at(payload[:exp])
        end

        if (raw = cookies[REFRESH_COOKIE])
          RefreshToken.find_by(
            token_digest: RefreshToken.digest(raw)
          )&.revoke!
        end

        cookies.delete(
          REFRESH_COOKIE,
          path: '/api/v1/auth'
        )

        head :no_content
      rescue JsonWebToken::DecodeError
        head :no_content
      end

      private

      def issue_session(user)
        access_token, _jti, expires_at =
          JsonWebToken.encode(user_id: user.id)

        raw_refresh, _record = RefreshToken.issue!(user: user)

        set_refresh_cookie(raw_refresh)

        render json: {
          access_token: access_token,
          expires_at: expires_at.iso8601,
          user: UserSerializer.new(user).as_json
        }, status: :ok
      end

      def set_refresh_cookie(raw)
        cookies[REFRESH_COOKIE] = {
          value: raw,
          httponly: true,
          secure: Rails.env.production?,
          same_site: :lax,
          path: '/api/v1/auth',
          expires: RefreshToken::TTL.from_now
        }
      end

      def invalid_refresh!(reason: 'Invalid or expired refresh token')
        cookies.delete(
          REFRESH_COOKIE,
          path: '/api/v1/auth'
        )

        render json: { error: reason }, status: :unauthorized
      end

      def bearer_token
        request.headers['Authorization'].to_s.split(' ', 2).last
      end
    end
  end
end


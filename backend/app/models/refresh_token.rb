class RefreshToken < ApplicationRecord
  TTL = 7.days

  belongs_to :user
  belongs_to :replaced_by, class_name: 'RefreshToken', optional: true

  validates :token_digest, presence: true, uniqueness: true
  validates :expires_at,   presence: true

  scope :active, -> { where(revoked_at: nil).where('expires_at > ?', Time.current) }

  def self.digest(raw)
    Digest::SHA256.hexdigest(raw)
  end

  # Returns [raw_token_to_send_to_client, persisted_record]
  def self.issue!(user:)
    raw = SecureRandom.hex(32)
    record = create!(user: user, token_digest: digest(raw), expires_at: TTL.from_now)
    [raw, record]
  end

  def revoked?
    revoked_at.present?
  end

  def expired?
    expires_at <= Time.current
  end

  # Rotation: this token is retired, a new one takes its place.
  def rotate!
    raw, new_token = self.class.issue!(user: user)
    update!(revoked_at: Time.current, replaced_by: new_token)
    [raw, new_token]
  end

  def revoke!
    update!(revoked_at: Time.current) unless revoked?
  end
end
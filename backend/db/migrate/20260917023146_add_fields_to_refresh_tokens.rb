class AddFieldsToRefreshTokens < ActiveRecord::Migration[8.1]
  def change
    add_reference :refresh_tokens, :user, null: false, foreign_key: true
    add_column :refresh_tokens, :token_digest, :string, null: false
    add_column :refresh_tokens, :expires_at, :datetime, null: false
    add_column :refresh_tokens, :revoked_at, :datetime

    add_reference :refresh_tokens, :replaced_by,
                  foreign_key: { to_table: :refresh_tokens }

    add_index :refresh_tokens, :token_digest, unique: true
  end
end
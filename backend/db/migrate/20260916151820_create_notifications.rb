class CreateNotifications < ActiveRecord::Migration[8.1]
  def change
    create_table :notifications do |t|
      t.references :user,    null: false, foreign_key: true
      t.references :expense, null: false, foreign_key: true

      t.string   :event_type, null: false
      t.string   :message,    null: false
      t.datetime :read_at

      t.timestamps
    end

    add_index :notifications, [:user_id, :read_at]
  end
end
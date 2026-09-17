class AddDeletedAtToExpenses < ActiveRecord::Migration[8.1]
  def change
    add_column :expenses, :deleted_at, :datetime

    # Supports "the expenses a user can currently see", which always
    # excludes soft-deleted rows.
    add_index :expenses, [:user_id, :deleted_at]
  end
end
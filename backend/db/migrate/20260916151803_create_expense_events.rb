class CreateExpenseEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :expense_events do |t|
      t.references :expense, null: false, foreign_key: true

      t.references :actor, null: true, foreign_key: { to_table: :users }

      t.string :from_state
      t.string :to_state, null: false
      t.string :action, null: false
      t.text   :comment

      t.datetime :created_at, null: false
    end

    add_index :expense_events, [:expense_id, :created_at]
  end
end
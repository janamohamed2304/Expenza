class CreateExpenses < ActiveRecord::Migration[8.1]
  def change
    create_table :expenses do |t|
      t.references :user,     null: false, foreign_key: true
      t.references :category, null: false, foreign_key: true

      t.string  :title,       null: false
      t.text    :description
      t.decimal :amount,      null: false, precision: 12, scale: 2
      t.date    :spent_on,    null: false
      t.integer :status,      null: false, default: 0

      t.datetime :submitted_at
      t.string   :payment_reference

      t.timestamps
    end

    add_index :expenses, [:user_id, :status]
    add_index :expenses, [:status, :spent_on]

    add_check_constraint :expenses,
                         'amount > 0 AND amount <= 100000',
                         name: 'expenses_amount_within_bounds'
  end
end
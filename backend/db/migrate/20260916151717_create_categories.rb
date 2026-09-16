class CreateCategories < ActiveRecord::Migration[8.1]
  def change
    create_table :categories do |t|
      t.string  :name,               null: false
      t.decimal :auto_approve_limit, null: false, default: 0, precision: 12, scale: 2
      t.boolean :active,             null: false, default: true

      t.timestamps
    end

    add_index :categories, 'LOWER(name)', unique: true, name: 'index_categories_on_lower_name'

    add_check_constraint :categories,
                         'auto_approve_limit >= 0',
                         name: 'categories_auto_approve_limit_non_negative'
  end
end

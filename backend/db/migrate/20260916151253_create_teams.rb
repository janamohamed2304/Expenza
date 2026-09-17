class CreateTeams < ActiveRecord::Migration[8.1]
  def change
    create_table :teams do |t|
      t.string     :name,    null: false
      t.references :manager, null: false, foreign_key: { to_table: :users }

      t.timestamps
    end

    add_index :teams, 'LOWER(name)', unique: true, name: 'index_teams_on_lower_name'
  end
end
class CreateSyncedProjects < ActiveRecord::Migration[8.1]
  def change
    create_table :projects do |t|
      t.string :user, null: false
      t.string :project_name, null: false
      t.string :title
      t.string :author
      t.text :description
      t.date :started_on
      t.text :journal
      t.string :commit_sha
      t.datetime :synced_at
      t.timestamps
    end

    add_index :projects, [ :user, :project_name ], unique: true
  end
end

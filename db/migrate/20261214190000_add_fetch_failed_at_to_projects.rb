class AddFetchFailedAtToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :fetch_failed_at, :datetime
  end
end

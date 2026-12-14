namespace :projects do
  desc "Fetch journals for all projects in submissions.yml into the database"
  task sync: :environment do
    SyncProjectsJob.perform_now
  end

  desc "Delete all synced projects"
  task drop: :environment do
    puts "Deleted #{Project.delete_all} projects."
  end
end

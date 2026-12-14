# This file should ensure the existence of records required to run the application in every environment (production,
# development, test). The code here should be idempotent so that it can be executed at any point in every environment.
# The data can then be loaded with the bin/rails db:seed command (or created alongside the database with db:setup).
#
# Example:
#
#   ["Action", "Comedy", "Drama", "Horror"].each do |genre_name|
#     MovieGenre.find_or_create_by!(name: genre_name)
#   end

# example journal shipped in the repo, the sync only loads what is in submissions.yml
if Rails.env.development?
  Dir.glob(Rails.root.join("content/projects/*/*/journal.md")).each do |path|
    user, project_name = path.split("/")[-3..-2].map(&:downcase)
    Project.find_or_initialize_by(user: user, project_name: project_name)
      .update!(Project.attributes_from_journal(File.read(path)))
  end
end

class Project < ApplicationRecord
  include MarkdownRenderable
  include HasFrontmatter

  SAFE_TAGS = (Rails::HTML5::SafeListSanitizer.allowed_tags.to_a +
    %w[table thead tbody tfoot tr th td caption details summary input figure figcaption]).freeze
  SAFE_ATTRIBUTES = (Rails::HTML5::SafeListSanitizer.allowed_attributes.to_a +
    %w[type checked disabled open align colspan rowspan]).freeze

  # rows that never synced are repos that could not be fetched
  scope :listed, -> { where.not(synced_at: nil) }
  scope :working, -> {
    where.not(journal: nil)
      .where.not(title: [ nil, "" ])
      .where.not(author: [ nil, "" ])
      .where.not(description: [ nil, "" ])
      .where.not(started_on: nil)
  }

  def self.highlighted_projects
    @highlighted_projects ||= YAML.load_file(Rails.root.join("config/highlighted_projects.yml"))
  end

  def self.find_journal(user, project_name)
    where.not(journal: [ nil, "" ]).find_by(user: user.to_s.downcase, project_name: project_name.to_s.downcase)
  end

  def self.attributes_from_journal(text)
    text = text.to_s.dup.force_encoding(Encoding::UTF_8).scrub.delete("\0")
    metadata, _ = parse_frontmatter(text)
    {
      journal: text,
      title: metadata["title"],
      author: metadata["author"],
      description: metadata["description"],
      started_on: metadata["created_at"]
    }
  end

  def is_highlighted?
    self.class.highlighted_projects.include?(github_slug)
  end

  def name
    title.presence || project_name.titleize
  end

  def github_slug
    "#{user}/#{project_name}"
  end

  def github_repo
    "https://github.com/#{github_slug}"
  end

  def author_display
    return "@#{user}" if author.blank?
    author
  end

  def user_link
    "https://github.com/#{user}"
  end

  def has_journal?
    journal.present?
  end

  def has_creation_date?
    started_on.present?
  end

  def formatted_created_at
    started_on&.strftime("%B %d, %Y")
  end

  def content
    return unless has_journal?
    _, body = self.class.parse_frontmatter(journal)
    html = self.class.render_markdown(body, user, project_name)
    ActionController::Base.helpers.sanitize(html, tags: SAFE_TAGS, attributes: SAFE_ATTRIBUTES)
  end
end

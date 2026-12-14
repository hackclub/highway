require "test_helper"
require "tmpdir"

class SyncProjectsJobTest < ActiveSupport::TestCase
  def make_repo(dir, files)
    system("git", "init", "-q", dir, exception: true)
    files.each { |name, body| File.write(File.join(dir, name), body) }
    system("git", "-C", dir, "add", ".", exception: true)
    system("git", "-C", dir, "-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-q", "-m", "init", exception: true)
  end

  test "fetch_journal reads Journal.md case insensitively without a checkout" do
    Dir.mktmpdir do |dir|
      make_repo(dir, "Journal.md" => "---\ntitle: Hi\n---\nbody", "big.bin" => "x")
      result = SyncProjectsJob.new.fetch_journal("file://#{dir}")

      assert_equal "---\ntitle: Hi\n---\nbody", result[:journal]
      assert_match(/\A\h{40}\z/, result[:commit_sha])
    end
  end

  test "fetch_journal returns a nil journal when the repo has none" do
    Dir.mktmpdir do |dir|
      make_repo(dir, "README.md" => "hi")
      result = SyncProjectsJob.new.fetch_journal("file://#{dir}")

      assert_nil result[:journal]
      assert result[:commit_sha].present?
    end
  end

  test "fetch_journal returns nil when the clone fails" do
    assert_nil SyncProjectsJob.new.fetch_journal("file:///nonexistent/repo")
  end

  test "sync_repo skips repos that failed recently without touching git" do
    job = SyncProjectsJob.new
    job.define_singleton_method(:git) { |*| raise "git should not run" }

    assert_nil job.send(:sync_repo, { url: "https://github.com/a/b.git", user: "a", project_name: "b" }, { failed_at: 1.hour.ago })
  end

  test "sync_repo retries failed repos after the backoff and reports failure" do
    job = SyncProjectsJob.new
    job.define_singleton_method(:git) { |*| [ nil, false ] }
    repo = { url: "https://github.com/a/b.git", user: "a", project_name: "b" }

    assert_equal({ user: "a", project_name: "b", failed: true }, job.send(:sync_repo, repo, { failed_at: 2.days.ago }))
  end

  test "save marks failures without clobbering earlier content and clears them on success" do
    job = SyncProjectsJob.new
    existing = projects(:journaled)

    job.send(:save, [ { user: existing.user, project_name: existing.project_name, failed: true }, { user: "new", project_name: "ghost", failed: true } ])

    assert existing.reload.fetch_failed_at.present?
    assert_equal "Cool Board", existing.title
    assert_nil Project.listed.find_by(user: "new")

    job.send(:save, [ { user: "new", project_name: "ghost", commit_sha: "abc", journal: "---\ntitle: Back\n---\nhi" } ])

    ghost = Project.find_by!(user: "new", project_name: "ghost")
    assert_nil ghost.fetch_failed_at
    assert_equal "Back", ghost.title
    assert Project.listed.exists?(id: ghost.id)
  end
end

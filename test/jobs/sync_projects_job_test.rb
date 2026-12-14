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
end

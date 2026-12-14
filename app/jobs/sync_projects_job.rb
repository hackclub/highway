require "open3"

class SyncProjectsJob < ApplicationJob
  include GoodJob::ActiveJobExtensions::Concurrency

  queue_as :default
  good_job_concurrency_rule(label: "sync-projects", apply_label: true, total_limit: 1)

  THREADS = 12
  RETRY_FAILED_AFTER = 1.day
  GIT_TIMEOUT = 120
  MAX_JOURNAL_BYTES = 512.kilobytes
  REPO_URL = %r{\Ahttps://github\.com/([^/]+)/([^/]+?)(?:\.git)?/?\z}i
  # no prompts for deleted or private repos; abort transfers that stall
  GIT_ENV = { "GIT_TERMINAL_PROMPT" => "0" }.freeze
  GIT_OPTS = [ "-c", "http.lowSpeedLimit=1000", "-c", "http.lowSpeedTime=30" ].freeze

  def perform
    repos = YAML.load_file(Rails.root.join("submissions.yml"))["projects"].filter_map do |url|
      match = REPO_URL.match(url.to_s.strip)
      unless match
        Rails.logger.warn "Skipping unrecognized project URL: #{url}"
        next
      end

      { url: "https://github.com/#{match[1]}/#{match[2]}.git", user: match[1].downcase, project_name: match[2].downcase }
    end.uniq { |r| [ r[:user], r[:project_name] ] }

    known = Project.pluck(:user, :project_name, :commit_sha, :fetch_failed_at).to_h { |u, n, sha, failed_at| [ [ u, n ], { sha: sha, failed_at: failed_at } ] }

    queue = Queue.new
    repos.each { |r| queue << r }
    results = Queue.new

    # git runs in threads, all database work stays on this thread
    THREADS.times.map do
      Thread.new do
        while (repo = queue.pop(true) rescue nil)
          results << sync_repo(repo, known[[ repo[:user], repo[:project_name] ]] || {})
        end
      end
    end.each(&:join)

    rows = []
    rows << results.pop until results.empty?
    rows.compact!
    save(rows)
    prune(repos)

    failed = rows.count { |r| r[:failed] }
    Rails.logger.info "Synced #{rows.size - failed} of #{repos.size} projects, #{failed} unreachable"
  end

  def fetch_journal(url)
    Dir.mktmpdir("project-sync") do |dir|
      _, ok = git("clone", "--depth", "1", "--no-checkout", "--filter=blob:none", "--quiet", url, dir)
      return unless ok

      sha, = git("-C", dir, "rev-parse", "HEAD")
      tree, = git("-C", dir, "ls-tree", "-l", "HEAD")
      entry = tree.to_s.lines.filter_map { |l| l.match(/\A\d+ blob (\h+)\s+(\d+|-)\t(.+)\n?\z/) }
                  .find { |m| m[3].downcase == "journal.md" }

      journal = nil
      if entry && entry[2].to_i <= MAX_JOURNAL_BYTES
        journal, ok = git("-C", dir, "cat-file", "blob", entry[1])
        return unless ok
      elsif entry
        Rails.logger.warn "journal.md in #{url} is #{entry[2]} bytes, skipping its content"
      end

      { commit_sha: sha.to_s.strip, journal: journal }
    end
  end

  private

  def sync_repo(repo, known)
    return if known[:failed_at] && known[:failed_at] > RETRY_FAILED_AFTER.ago

    head, ok = git("ls-remote", repo[:url], "HEAD")
    return failure(repo) unless ok

    remote_sha = head.to_s.split.first
    return if remote_sha.present? && remote_sha == known[:sha]

    fetched = fetch_journal(repo[:url])
    return failure(repo) unless fetched

    repo.slice(:user, :project_name).merge(fetched)
  end

  def failure(repo)
    repo.slice(:user, :project_name).merge(failed: true)
  end

  def save(rows)
    failed, fetched = rows.partition { |r| r[:failed] }
    now = Time.current

    fetched.each_slice(100) do |batch|
      records = batch.map do |row|
        attrs = row[:journal].nil? ? { journal: nil, title: nil, author: nil, description: nil, started_on: nil } : Project.attributes_from_journal(row[:journal])
        row.slice(:user, :project_name, :commit_sha).merge(attrs).merge(synced_at: now, fetch_failed_at: nil)
      end
      Project.upsert_all(records, unique_by: [ :user, :project_name ])
    end

    # keeps whatever was synced before, only marks when the last attempt failed
    failed.each_slice(100) do |batch|
      records = batch.map { |row| row.slice(:user, :project_name).merge(fetch_failed_at: now) }
      Project.upsert_all(records, unique_by: [ :user, :project_name ], update_only: [ :fetch_failed_at ])
    end
  end

  def prune(repos)
    return if repos.empty?

    wanted = repos.to_set { |r| [ r[:user], r[:project_name] ] }
    stale = Project.pluck(:id, :user, :project_name).reject { |_, u, n| wanted.include?([ u, n ]) }.map(&:first)
    Project.where(id: stale).delete_all if stale.any?
  end

  def git(*args)
    target = args.find { |a| a.to_s.start_with?("https://", "file://") } || args.last
    out = err = status = nil
    Open3.popen3(GIT_ENV, "git", *GIT_OPTS, *args, pgroup: true) do |stdin, stdout, stderr, wait|
      stdin.close
      readers = [ Thread.new { stdout.read }, Thread.new { stderr.read } ]
      unless wait.join(GIT_TIMEOUT)
        Process.kill("KILL", -wait.pid) rescue nil
        Rails.logger.error "git #{args.first} timed out: #{target}"
        return [ nil, false ]
      end
      out, err = readers.map(&:value)
      status = wait.value
    end

    Rails.logger.warn "git #{args.first} failed (#{target}): #{err.to_s.strip.lines.last}" unless status.success?
    [ out.to_s.dup.force_encoding(Encoding::UTF_8).scrub, status.success? ]
  end
end

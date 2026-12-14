require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  test "attributes_from_journal parses frontmatter" do
    attrs = Project.attributes_from_journal("---\ntitle: T\nauthor: A\ndescription: D\ncreated_at: \"2026-03-04\"\n---\nbody\0")

    assert_equal "T", attrs[:title]
    assert_equal Date.new(2026, 3, 4), attrs[:started_on]
    assert_not_includes attrs[:journal], "\0"
  end

  test "content renders the body and rewrites relative images" do
    html = projects(:journaled).content

    assert_includes html, "<h1>Day 1</h1>"
    assert_includes html, "/projects/someuser/cool-board/pcb.png"
    assert_not_includes html, "title: Cool Board"
  end

  test "find_journal is case insensitive and skips projects without a journal" do
    assert_equal projects(:journaled), Project.find_journal("SomeUser", "Cool-Board")
    assert_nil Project.find_journal("otheruser", "no-journal")
  end

  test "formatted_created_at" do
    assert_equal "January 02, 2026", projects(:journaled).formatted_created_at
    assert_nil projects(:bare).formatted_created_at
  end

  test "unquoted yaml dates still parse" do
    attrs = Project.attributes_from_journal("---\ntitle: T\ncreated_at: 2026-03-04\n---\nbody")

    assert_equal "T", attrs[:title]
    assert_equal Date.new(2026, 3, 4), attrs[:started_on]
  end

  test "content strips scripts, handlers and javascript urls but keeps formatting" do
    project = Project.new(user: "u", project_name: "p", journal: <<~MD)
      ---
      title: T
      ---
      <script>alert(1)</script>
      <img src="x.png" onerror="alert(2)">
      [click](javascript:alert(3))

      <details><summary>more</summary>hidden</details>

      | a | b |
      |---|---|
      | 1 | 2 |
    MD
    html = project.content

    assert_not_includes html, "<script"
    assert_not_includes html, "onerror"
    assert_not_includes html, "javascript:"
    assert_includes html, "<details>"
    assert_includes html, "<table>"
    assert_includes html, "/projects/u/p/x.png"
  end
end

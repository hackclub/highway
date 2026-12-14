require "test_helper"

class ProjectsControllerTest < ActionDispatch::IntegrationTest
  test "index lists projects" do
    get "/projects"

    assert_response :success
    assert_select "h1", text: "Cool Board"
    assert_select "a", text: /ghost\/deleted-repo/, count: 0
  end

  test "show renders the journal" do
    get "/projects/SomeUser/cool-board"

    assert_response :success
    assert_select "h1", text: "Day 1"
  end

  test "show 404s without a journal" do
    get "/projects/otheruser/no-journal"

    assert_response :not_found
  end
end

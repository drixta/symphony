defmodule SymphonyElixir.GitHubProjectsLiveTest do
  use SymphonyElixir.TestSupport

  alias SymphonyElixir.GitHub.ProjectsClient

  @moduletag :github_projects_live

  if System.get_env("SYMPHONY_RUN_LIVE_GITHUB_PROJECTS") != "1" do
    @moduletag skip: "set SYMPHONY_RUN_LIVE_GITHUB_PROJECTS=1 to enable the read-only GitHub Projects smoke test"
  end

  test "reads the live drixta CMA AI project without mutating it" do
    load_env_file("/Users/openclaw/apps/realtor-cma/.env.local")

    if System.get_env("GH_TOKEN") in [nil, ""] do
      flunk("GH_TOKEN is required for the read-only GitHub Projects smoke test")
    end

    write_workflow_file!(Workflow.workflow_file_path(),
      tracker_kind: "github_projects",
      tracker_api_token: "$GH_TOKEN",
      tracker_project_slug: nil,
      tracker_owner: "drixta",
      tracker_owner_type: "user",
      tracker_project_number: 1,
      tracker_repository: "drixta/realtor-cma",
      tracker_status_field: "Status"
    )

    assert {:ok, project} = ProjectsClient.fetch_project_overview()
    assert project["title"] == "CMA AI"

    assert {:ok, field} = ProjectsClient.status_field_for_test(project)
    assert field["name"] == "Status"
    assert Enum.any?(field["options"], &(&1["name"] == "Done"))
  end

  defp load_env_file(path) do
    if File.exists?(path) do
      path
      |> File.read!()
      |> String.split("\n")
      |> Enum.each(&put_env_line/1)
    end
  end

  defp put_env_line(line) do
    line = String.trim(line)

    cond do
      line == "" or String.starts_with?(line, "#") ->
        :ok

      not String.contains?(line, "=") ->
        :ok

      true ->
        [key, value] = String.split(line, "=", parts: 2)
        System.put_env(String.trim(key), trim_env_value(value))
    end
  end

  defp trim_env_value(value) do
    value
    |> String.trim()
    |> String.trim_leading("\"")
    |> String.trim_trailing("\"")
    |> String.trim_leading("'")
    |> String.trim_trailing("'")
  end
end

defmodule SymphonyElixir.GitHubProjectsTest do
  use SymphonyElixir.TestSupport

  alias SymphonyElixir.GitHub.ProjectsAdapter
  alias SymphonyElixir.GitHub.ProjectsClient

  defmodule FakeGitHubClient do
    def graphql(query, variables) do
      send(self(), {:github_graphql_called, query, variables})

      case Process.get({__MODULE__, :graphql_results}) do
        [result | rest] ->
          Process.put({__MODULE__, :graphql_results}, rest)
          result

        _ ->
          Process.get({__MODULE__, :graphql_result})
      end
    end
  end

  defmodule FakeGitHubProjectsClient do
    def fetch_candidate_issues do
      send(self(), :github_fetch_candidate_issues_called)
      {:ok, [:candidate]}
    end

    def fetch_issues_by_states(states) do
      send(self(), {:github_fetch_issues_by_states_called, states})
      {:ok, states}
    end

    def fetch_issue_states_by_ids(issue_ids) do
      send(self(), {:github_fetch_issue_states_by_ids_called, issue_ids})
      {:ok, issue_ids}
    end

    def create_comment(issue_id, body) do
      send(self(), {:github_create_comment_called, issue_id, body})
      :ok
    end

    def update_issue_state(issue_id, state_name) do
      send(self(), {:github_update_issue_state_called, issue_id, state_name})
      :ok
    end
  end

  setup do
    Application.put_env(:symphony_elixir, :github_client_module, FakeGitHubClient)
    :ok
  end

  test "github projects config parses, validates, and resolves GH_TOKEN" do
    previous_linear_api_key = System.get_env("LINEAR_API_KEY")
    previous_github_token = System.get_env("GH_TOKEN")

    on_exit(fn ->
      restore_env("LINEAR_API_KEY", previous_linear_api_key)
      restore_env("GH_TOKEN", previous_github_token)
    end)

    System.put_env("LINEAR_API_KEY", "linear-token-must-not-be-used")
    System.put_env("GH_TOKEN", "github-token")

    write_github_workflow!(tracker_api_token: nil)

    tracker = Config.settings!().tracker
    assert tracker.kind == "github_projects"
    assert tracker.api_key == "github-token"
    assert tracker.owner == "drixta"
    assert tracker.owner_type == "user"
    assert tracker.project_number == 1
    assert tracker.repository == "drixta/realtor-cma"
    assert tracker.status_field == "Status"
    assert :ok = Config.validate!()
  end

  test "github projects config rejects missing or invalid project settings" do
    write_github_workflow!(tracker_owner: nil)
    assert {:error, :missing_github_project_owner} = Config.validate!()

    write_github_workflow!(tracker_owner_type: "team")
    assert {:error, {:invalid_github_project_owner_type, "team"}} = Config.validate!()

    write_github_workflow!(tracker_project_number: nil)
    assert {:error, :missing_github_project_number} = Config.validate!()

    write_github_workflow!(tracker_repository: "not-a-repo")
    assert {:error, :invalid_github_project_repository} = Config.validate!()
  end

  test "tracker routes github_projects to the GitHub Projects adapter" do
    Application.put_env(:symphony_elixir, :github_projects_client_module, FakeGitHubProjectsClient)
    write_github_workflow!()

    assert SymphonyElixir.Tracker.adapter() == ProjectsAdapter
    assert {:ok, [:candidate]} = SymphonyElixir.Tracker.fetch_candidate_issues()
    assert_receive :github_fetch_candidate_issues_called

    assert {:ok, ["Todo"]} = SymphonyElixir.Tracker.fetch_issues_by_states(["Todo"])
    assert_receive {:github_fetch_issues_by_states_called, ["Todo"]}

    assert {:ok, ["item-1"]} = SymphonyElixir.Tracker.fetch_issue_states_by_ids(["item-1"])
    assert_receive {:github_fetch_issue_states_by_ids_called, ["item-1"]}

    assert :ok = SymphonyElixir.Tracker.create_comment("item-1", "hello")
    assert_receive {:github_create_comment_called, "item-1", "hello"}

    assert :ok = SymphonyElixir.Tracker.update_issue_state("item-1", "Done")
    assert_receive {:github_update_issue_state_called, "item-1", "Done"}
  end

  test "fetch_candidate_issues pages Project V2 items and filters executable open issues" do
    write_github_workflow!(tracker_active_states: ["Todo", "In Progress"])

    Process.put(
      {FakeGitHubClient, :graphql_results},
      [
        {:ok,
         project_items_response(
           [
             candidate_item("item-1", 42, "Todo", priority: "P1"),
             candidate_item("ready-alias", 41, "Ready")
           ],
           true,
           "cursor-1"
         )},
        {:ok,
         project_items_response(
           [
             candidate_item("item-2", 43, "In Progress", labels: ["BUG", "Backend"]),
             candidate_item("closed", 44, "Todo", state: "CLOSED"),
             candidate_item("other-repo", 45, "Todo", repository: "drixta/other"),
             candidate_item("done", 46, "Done"),
             archived_item(),
             pull_request_item(),
             draft_item()
           ],
           false,
           nil
         )}
      ]
    )

    assert {:ok, [first, ready_alias, second]} = ProjectsClient.fetch_candidate_issues()

    assert first.id == "item-1"
    assert first.identifier == "#42"
    assert first.state == "Todo"
    assert first.priority == 2
    assert first.labels == ["enhancement"]
    assert first.assigned_to_worker == true
    assert first.created_at == ~U[2026-05-01 12:00:00Z]

    assert ready_alias.id == "ready-alias"
    assert ready_alias.identifier == "#41"
    assert ready_alias.state == "Todo"

    assert second.id == "item-2"
    assert second.identifier == "#43"
    assert second.state == "In Progress"
    assert second.labels == ["bug", "backend"]

    assert_receive {:github_graphql_called, query, variables}
    assert query =~ "user(login: $owner)"
    assert variables.owner == "drixta"
    assert variables.number == 1
    assert variables.after == nil

    assert_receive {:github_graphql_called, _query, variables}
    assert variables.after == "cursor-1"
  end

  test "fetch_issue_states_by_ids refreshes Project item state by Project item ID" do
    write_github_workflow!()

    Process.put(
      {FakeGitHubClient, :graphql_result},
      {:ok,
       %{
         "data" => %{
           "nodes" => [
             candidate_item("item-2", 43, "In Progress"),
             candidate_item("item-1", 42, "Todo"),
             nil,
             pull_request_item()
           ]
         }
       }}
    )

    assert {:ok, [first, second]} = ProjectsClient.fetch_issue_states_by_ids(["item-1", "item-2", "missing"])
    assert Enum.map([first, second], & &1.id) == ["item-1", "item-2"]
    assert Enum.map([first, second], & &1.state) == ["Todo", "In Progress"]

    assert_receive {:github_graphql_called, query, variables}
    assert query =~ "nodes(ids: $ids)"
    assert variables.ids == ["item-1", "item-2", "missing"]
  end

  test "fetch_issue_states_by_ids ignores issue items without a Project Status value" do
    write_github_workflow!()

    Process.put(
      {FakeGitHubClient, :graphql_result},
      {:ok, %{"data" => %{"nodes" => [candidate_item("item-1", 42, nil)]}}}
    )

    assert {:ok, []} = ProjectsClient.fetch_issue_states_by_ids(["item-1"])
  end

  test "fetch_issue_states_by_ids returns closed terminal Project items" do
    write_github_workflow!()

    Process.put(
      {FakeGitHubClient, :graphql_result},
      {:ok,
       %{
         "data" => %{
           "nodes" => [
             candidate_item("item-1", 42, "Done", state: "CLOSED")
           ]
         }
       }}
    )

    assert {:ok, [issue]} = ProjectsClient.fetch_issue_states_by_ids(["item-1"])
    assert issue.id == "item-1"
    assert issue.identifier == "#42"
    assert issue.state == "Done"
  end

  test "fetch_candidate_issues accepts configured alias states" do
    write_github_workflow!(tracker_active_states: ["Ready"])

    Process.put(
      {FakeGitHubClient, :graphql_result},
      {:ok, project_items_response([candidate_item("ready-alias", 41, "Ready")], false, nil)}
    )

    assert {:ok, [issue]} = ProjectsClient.fetch_candidate_issues()
    assert issue.id == "ready-alias"
    assert issue.state == "Todo"
  end

  test "create_comment resolves Project item content and writes an issue comment" do
    write_github_workflow!()

    Process.put(
      {FakeGitHubClient, :graphql_results},
      [
        {:ok, %{"data" => %{"nodes" => [candidate_item("item-1", 42, "Todo", issue_id: "issue-node-1")]}}},
        {:ok, %{"data" => %{"addComment" => %{"commentEdge" => %{"node" => %{"id" => "comment-1"}}}}}}
      ]
    )

    assert :ok = ProjectsClient.create_comment("item-1", "comment body")

    assert_receive {:github_graphql_called, query, variables}
    assert query =~ "nodes(ids: $ids)"
    assert variables.ids == ["item-1"]

    assert_receive {:github_graphql_called, query, variables}
    assert query =~ "addComment"
    assert variables == %{subjectId: "issue-node-1", body: "comment body"}
  end

  test "create_comment returns distinct errors for missing or non-issue Project items" do
    write_github_workflow!()

    Process.put({FakeGitHubClient, :graphql_result}, {:ok, %{"data" => %{"nodes" => []}}})
    assert {:error, :github_project_item_not_found} = ProjectsClient.create_comment("missing", "body")

    Process.put({FakeGitHubClient, :graphql_result}, {:ok, %{"data" => %{"nodes" => [pull_request_item()]}}})
    assert {:error, :github_project_item_not_issue} = ProjectsClient.create_comment("pr-item", "body")
  end

  test "create_comment preserves GitHub GraphQL mutation errors" do
    write_github_workflow!()

    errors = [%{"message" => "Resource not accessible by integration"}]

    Process.put(
      {FakeGitHubClient, :graphql_results},
      [
        {:ok, %{"data" => %{"nodes" => [candidate_item("item-1", 42, "Todo", issue_id: "issue-node-1")]}}},
        {:ok, %{"errors" => errors}}
      ]
    )

    assert {:error, {:github_graphql_errors, ^errors}} = ProjectsClient.create_comment("item-1", "comment body")
  end

  test "update_issue_state resolves Status field and option before mutating item field value" do
    write_github_workflow!()

    Process.put(
      {FakeGitHubClient, :graphql_results},
      [
        {:ok, %{"data" => %{"nodes" => [candidate_item("item-1", 42, "Todo")]}}},
        {:ok, project_overview_response()},
        {:ok,
         %{
           "data" => %{
             "updateProjectV2ItemFieldValue" => %{
               "projectV2Item" => %{"id" => "item-1"}
             }
           }
         }}
      ]
    )

    assert :ok = ProjectsClient.update_issue_state("item-1", "in progress")

    assert_receive {:github_graphql_called, query, variables}
    assert query =~ "nodes(ids: $ids)"
    assert variables.ids == ["item-1"]

    assert_receive {:github_graphql_called, query, variables}
    assert query =~ "projectV2(number: $number)"
    assert variables == %{owner: "drixta", number: 1, fieldFirst: 50}

    assert_receive {:github_graphql_called, query, variables}
    assert query =~ "updateProjectV2ItemFieldValue"

    assert variables == %{
             projectId: "project-1",
             itemId: "item-1",
             fieldId: "status-field-1",
             optionId: "in-progress-option"
           }
  end

  test "update_issue_state accepts status aliases and rejects non-issue Project items" do
    write_github_workflow!()

    Process.put(
      {FakeGitHubClient, :graphql_results},
      [
        {:ok, %{"data" => %{"nodes" => [candidate_item("item-1", 42, "Todo")]}}},
        {:ok, project_overview_response()},
        {:ok,
         %{
           "data" => %{
             "updateProjectV2ItemFieldValue" => %{
               "projectV2Item" => %{"id" => "item-1"}
             }
           }
         }}
      ]
    )

    assert :ok = ProjectsClient.update_issue_state("item-1", "Ready")

    assert_receive {:github_graphql_called, query, _variables}
    assert query =~ "nodes(ids: $ids)"

    assert_receive {:github_graphql_called, query, _variables}
    assert query =~ "projectV2(number: $number)"

    assert_receive {:github_graphql_called, query, variables}
    assert query =~ "updateProjectV2ItemFieldValue"
    assert variables.optionId == "todo-option"

    Process.put({FakeGitHubClient, :graphql_result}, {:ok, %{"data" => %{"nodes" => [pull_request_item()]}}})
    assert {:error, :github_project_item_not_issue} = ProjectsClient.update_issue_state("pr-item", "Done")
  end

  test "update_issue_state reports missing Status field or option clearly" do
    write_github_workflow!()

    Process.put(
      {FakeGitHubClient, :graphql_results},
      [
        {:ok, %{"data" => %{"nodes" => [candidate_item("item-1", 42, "Todo")]}}},
        {:ok, project_overview_response(fields: [])}
      ]
    )

    assert {:error, {:github_project_status_field_not_found, "Status"}} =
             ProjectsClient.update_issue_state("item-1", "Done")

    Process.put(
      {FakeGitHubClient, :graphql_results},
      [
        {:ok, %{"data" => %{"nodes" => [candidate_item("item-1", 42, "Todo")]}}},
        {:ok, project_overview_response()}
      ]
    )

    assert {:error, {:github_project_status_option_not_found, "Missing"}} =
             ProjectsClient.update_issue_state("item-1", "Missing")
  end

  test "update_issue_state preserves GitHub GraphQL mutation errors" do
    write_github_workflow!()

    errors = [%{"message" => "Could not resolve to a node"}]

    Process.put(
      {FakeGitHubClient, :graphql_results},
      [
        {:ok, %{"data" => %{"nodes" => [candidate_item("item-1", 42, "Todo")]}}},
        {:ok, project_overview_response()},
        {:ok, %{"errors" => errors}}
      ]
    )

    assert {:error, {:github_graphql_errors, ^errors}} = ProjectsClient.update_issue_state("item-1", "Done")
  end

  test "status normalization is read-only unless explicitly allowed" do
    write_github_workflow!()

    assert {:error, :github_project_status_normalization_requires_explicit_mutation} =
             ProjectsClient.normalize_status_options()
  end

  test "status normalization mutation preserves existing option IDs when explicitly allowed" do
    write_github_workflow!()

    Process.put(
      {FakeGitHubClient, :graphql_results},
      [
        {:ok, live_project_overview_response()},
        {:ok,
         %{
           "data" => %{
             "updateProjectV2Field" => %{
               "projectV2Field" => %{
                 "id" => "PVTSSF_lAHOACjp6c4BWXbozhRsYEQ",
                 "name" => "Status",
                 "options" => [
                   %{"id" => "f75ad846", "name" => "Backlog"},
                   %{"id" => "planning-option", "name" => "Planning"},
                   %{"id" => "61e4505c", "name" => "Todo"},
                   %{"id" => "47fc9ee4", "name" => "In Progress"},
                   %{"id" => "df73e18b", "name" => "Human Review"},
                   %{"id" => "rework-option", "name" => "Rework"},
                   %{"id" => "merging-option", "name" => "Merging"},
                   %{"id" => "98236657", "name" => "Done"},
                   %{"id" => "canceled-option", "name" => "Canceled"},
                   %{"id" => "duplicate-option", "name" => "Duplicate"}
                 ]
               }
             }
           }
         }}
      ]
    )

    assert :ok = ProjectsClient.normalize_status_options(allow_mutation: true)

    assert_receive {:github_graphql_called, query, _variables}
    assert query =~ "projectV2(number: $number)"

    assert_receive {:github_graphql_called, query, variables}
    assert query =~ "updateProjectV2Field"
    refute Map.has_key?(variables, :projectId)

    option_by_name = Map.new(variables.options, &{&1.name, &1})

    assert variables.fieldId == "PVTSSF_lAHOACjp6c4BWXbozhRsYEQ"
    assert option_by_name["Backlog"].id == "f75ad846"
    assert option_by_name["Todo"].id == "61e4505c"
    assert option_by_name["In Progress"].id == "47fc9ee4"
    assert option_by_name["Human Review"].id == "df73e18b"
    assert option_by_name["Done"].id == "98236657"
    refute Map.has_key?(option_by_name["Planning"], :id)
  end

  test "status normalization rejects unknown live options before mutating" do
    write_github_workflow!()

    project =
      put_in(
        live_project_overview_response(),
        ["data", "user", "projectV2", "fields", "nodes", Access.at(0), "options"],
        [%{"id" => "blocked-option", "name" => "Blocked"} | live_status_options()]
      )

    Process.put({FakeGitHubClient, :graphql_result}, {:ok, project})

    assert {:error, {:github_project_status_preflight_unknown_options, ["Blocked"]}} =
             ProjectsClient.normalize_status_options(allow_mutation: true)

    assert_receive {:github_graphql_called, query, _variables}
    assert query =~ "projectV2(number: $number)"
    refute_receive {:github_graphql_called, _, _}
  end

  defp write_github_workflow!(overrides \\ []) do
    write_workflow_file!(
      Workflow.workflow_file_path(),
      Keyword.merge(
        [
          tracker_kind: "github_projects",
          tracker_api_token: "github-token",
          tracker_project_slug: nil,
          tracker_owner: "drixta",
          tracker_owner_type: "user",
          tracker_project_number: 1,
          tracker_repository: "drixta/realtor-cma",
          tracker_status_field: "Status"
        ],
        overrides
      )
    )
  end

  defp project_items_response(items, has_next_page, end_cursor) do
    %{
      "data" => %{
        "user" => %{
          "projectV2" =>
            project_base()
            |> Map.put("items", %{
              "nodes" => items,
              "pageInfo" => %{"hasNextPage" => has_next_page, "endCursor" => end_cursor}
            })
        }
      }
    }
  end

  defp project_overview_response(overrides \\ []) do
    fields = Keyword.get(overrides, :fields, project_fields())

    %{
      "data" => %{
        "user" => %{
          "projectV2" => project_base() |> Map.put("fields", %{"nodes" => fields})
        }
      }
    }
  end

  defp live_project_overview_response do
    %{
      "data" => %{
        "user" => %{
          "projectV2" => %{
            "id" => "PVT_kwHOACjp6c4BWXbo",
            "title" => "CMA AI",
            "url" => "https://github.com/users/drixta/projects/1",
            "fields" => %{
              "nodes" => [
                %{
                  "id" => "PVTSSF_lAHOACjp6c4BWXbozhRsYEQ",
                  "name" => "Status",
                  "options" => live_status_options()
                }
              ]
            }
          }
        }
      }
    }
  end

  defp live_status_options do
    [
      %{"id" => "f75ad846", "name" => "Backlog"},
      %{"id" => "61e4505c", "name" => "Ready"},
      %{"id" => "47fc9ee4", "name" => "In progress"},
      %{"id" => "df73e18b", "name" => "In review"},
      %{"id" => "98236657", "name" => "Done"}
    ]
  end

  defp project_base do
    %{
      "id" => "project-1",
      "title" => "CMA AI",
      "url" => "https://github.com/users/drixta/projects/1",
      "fields" => %{"nodes" => project_fields()}
    }
  end

  defp project_fields do
    [
      %{
        "id" => "status-field-1",
        "name" => "Status",
        "options" => [
          %{"id" => "todo-option", "name" => "Todo"},
          %{"id" => "in-progress-option", "name" => "In Progress"},
          %{"id" => "done-option", "name" => "Done"}
        ]
      },
      %{
        "id" => "priority-field-1",
        "name" => "Priority",
        "options" => [
          %{"id" => "p1-option", "name" => "P1"}
        ]
      }
    ]
  end

  defp candidate_item(id, number, status, opts \\ []) do
    %{
      "id" => id,
      "type" => "ISSUE",
      "isArchived" => Keyword.get(opts, :archived, false),
      "content" => %{
        "__typename" => "Issue",
        "id" => Keyword.get(opts, :issue_id, "issue-node-#{number}"),
        "number" => number,
        "title" => "Issue #{number}",
        "body" => "Body #{number}",
        "url" => "https://github.com/drixta/realtor-cma/issues/#{number}",
        "state" => Keyword.get(opts, :state, "OPEN"),
        "repository" => %{"nameWithOwner" => Keyword.get(opts, :repository, "drixta/realtor-cma")},
        "labels" => %{
          "nodes" =>
            opts
            |> Keyword.get(:labels, ["Enhancement"])
            |> Enum.map(&%{"name" => &1})
        },
        "createdAt" => "2026-05-01T12:00:00Z",
        "updatedAt" => "2026-05-01T12:30:00Z"
      },
      "fieldValues" => %{
        "nodes" => [
          %{"name" => status, "optionId" => "#{status}-option", "field" => %{"id" => "status-field-1", "name" => "Status"}},
          %{
            "name" => Keyword.get(opts, :priority, "P2"),
            "optionId" => "priority-option",
            "field" => %{"id" => "priority-field-1", "name" => "Priority"}
          }
        ]
      },
      "statusValue" => %{
        "name" => status,
        "optionId" => "#{status}-option",
        "field" => %{"id" => "status-field-1", "name" => "Status"}
      },
      "priorityValue" => %{
        "name" => Keyword.get(opts, :priority, "P2"),
        "optionId" => "priority-option",
        "field" => %{"id" => "priority-field-1", "name" => "Priority"}
      }
    }
  end

  defp archived_item, do: candidate_item("archived", 50, "Todo", archived: true)

  defp pull_request_item do
    %{
      "id" => "pr-item",
      "type" => "PULL_REQUEST",
      "isArchived" => false,
      "content" => %{"__typename" => "PullRequest", "id" => "pr-1"},
      "fieldValues" => %{"nodes" => []}
    }
  end

  defp draft_item do
    %{
      "id" => "draft-item",
      "type" => "DRAFT_ISSUE",
      "isArchived" => false,
      "content" => %{"__typename" => "DraftIssue", "id" => "draft-1", "title" => "Draft"},
      "fieldValues" => %{"nodes" => []}
    }
  end
end

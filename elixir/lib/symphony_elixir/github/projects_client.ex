defmodule SymphonyElixir.GitHub.ProjectsClient do
  @moduledoc """
  GitHub Projects V2 tracker client.
  """

  alias SymphonyElixir.Config
  alias SymphonyElixir.GitHub.Client
  alias SymphonyElixir.Tracker.Issue

  @item_page_size 50
  @field_value_page_size 50
  @field_page_size 50

  @target_status_options [
    %{name: "Backlog", color: "GRAY", known_id: "f75ad846", aliases: ["Backlog"]},
    %{name: "Planning", color: "PURPLE", aliases: ["Planning"]},
    %{name: "Todo", color: "BLUE", known_id: "61e4505c", aliases: ["Todo", "Ready"]},
    %{name: "In Progress", color: "YELLOW", known_id: "47fc9ee4", aliases: ["In Progress", "In progress"]},
    %{name: "Human Review", color: "ORANGE", known_id: "df73e18b", aliases: ["Human Review", "In review"]},
    %{name: "Rework", color: "RED", aliases: ["Rework"]},
    %{name: "Merging", color: "PINK", aliases: ["Merging"]},
    %{name: "Done", color: "GREEN", known_id: "98236657", aliases: ["Done"]},
    %{name: "Canceled", color: "GRAY", aliases: ["Canceled", "Cancelled"]},
    %{name: "Duplicate", color: "GRAY", aliases: ["Duplicate"]}
  ]

  @project_items_selection """
  id
  title
  url
  fields(first: $fieldFirst) {
    nodes {
      ... on ProjectV2Field {
        id
        name
      }
      ... on ProjectV2SingleSelectField {
        id
        name
        options {
          id
          name
        }
      }
    }
  }
  items(first: $first, after: $after) {
    nodes {
      id
      type
      isArchived
      content {
        __typename
        ... on Issue {
          id
          number
          title
          body
          url
          state
          createdAt
          updatedAt
          repository {
            nameWithOwner
          }
          labels(first: 50) {
            nodes {
              name
            }
          }
        }
        ... on PullRequest {
          id
        }
        ... on DraftIssue {
          id
          title
        }
      }
      fieldValues(first: $fieldValueFirst) {
        nodes {
          ... on ProjectV2ItemFieldSingleSelectValue {
            name
            optionId
            field {
              ... on ProjectV2FieldCommon {
                id
                name
              }
            }
          }
        }
      }
      statusValue: fieldValueByName(name: $statusFieldName) {
        ... on ProjectV2ItemFieldSingleSelectValue {
          name
          optionId
          field {
            ... on ProjectV2FieldCommon {
              id
              name
            }
          }
        }
      }
      priorityValue: fieldValueByName(name: "Priority") {
        ... on ProjectV2ItemFieldSingleSelectValue {
          name
          optionId
          field {
            ... on ProjectV2FieldCommon {
              id
              name
            }
          }
        }
      }
    }
    pageInfo {
      hasNextPage
      endCursor
    }
  }
  """

  @user_project_items_query """
  query SymphonyGitHubUserProjectItems(
    $owner: String!,
    $number: Int!,
    $first: Int!,
    $fieldFirst: Int!,
    $fieldValueFirst: Int!,
    $statusFieldName: String!,
    $after: String
  ) {
    user(login: $owner) {
      projectV2(number: $number) {
        #{@project_items_selection}
      }
    }
  }
  """

  @organization_project_items_query """
  query SymphonyGitHubOrganizationProjectItems(
    $owner: String!,
    $number: Int!,
    $first: Int!,
    $fieldFirst: Int!,
    $fieldValueFirst: Int!,
    $statusFieldName: String!,
    $after: String
  ) {
    organization(login: $owner) {
      projectV2(number: $number) {
        #{@project_items_selection}
      }
    }
  }
  """

  @project_overview_selection """
  id
  title
  url
  fields(first: $fieldFirst) {
    nodes {
      ... on ProjectV2Field {
        id
        name
      }
      ... on ProjectV2SingleSelectField {
        id
        name
        options {
          id
          name
        }
      }
    }
  }
  """

  @user_project_overview_query """
  query SymphonyGitHubUserProjectOverview($owner: String!, $number: Int!, $fieldFirst: Int!) {
    user(login: $owner) {
      projectV2(number: $number) {
        #{@project_overview_selection}
      }
    }
  }
  """

  @organization_project_overview_query """
  query SymphonyGitHubOrganizationProjectOverview($owner: String!, $number: Int!, $fieldFirst: Int!) {
    organization(login: $owner) {
      projectV2(number: $number) {
        #{@project_overview_selection}
      }
    }
  }
  """

  @items_by_id_query """
  query SymphonyGitHubProjectItemsById($ids: [ID!]!, $fieldValueFirst: Int!, $statusFieldName: String!) {
    nodes(ids: $ids) {
      ... on ProjectV2Item {
        id
        type
        isArchived
        content {
          __typename
          ... on Issue {
            id
            number
            title
            body
            url
            state
            createdAt
            updatedAt
            repository {
              nameWithOwner
            }
            labels(first: 50) {
              nodes {
                name
              }
            }
          }
          ... on PullRequest {
            id
          }
          ... on DraftIssue {
            id
            title
          }
        }
        fieldValues(first: $fieldValueFirst) {
          nodes {
            ... on ProjectV2ItemFieldSingleSelectValue {
              name
              optionId
              field {
                ... on ProjectV2FieldCommon {
                  id
                  name
                }
              }
            }
          }
        }
        statusValue: fieldValueByName(name: $statusFieldName) {
          ... on ProjectV2ItemFieldSingleSelectValue {
            name
            optionId
            field {
              ... on ProjectV2FieldCommon {
                id
                name
              }
            }
          }
        }
        priorityValue: fieldValueByName(name: "Priority") {
          ... on ProjectV2ItemFieldSingleSelectValue {
            name
            optionId
            field {
              ... on ProjectV2FieldCommon {
                id
                name
              }
            }
          }
        }
      }
    }
  }
  """

  @add_comment_mutation """
  mutation SymphonyGitHubAddComment($subjectId: ID!, $body: String!) {
    addComment(input: {subjectId: $subjectId, body: $body}) {
      commentEdge {
        node {
          id
        }
      }
    }
  }
  """

  @update_status_mutation """
  mutation SymphonyGitHubUpdateProjectStatus(
    $projectId: ID!,
    $itemId: ID!,
    $fieldId: ID!,
    $optionId: String!
  ) {
    updateProjectV2ItemFieldValue(
      input: {
        projectId: $projectId,
        itemId: $itemId,
        fieldId: $fieldId,
        value: {singleSelectOptionId: $optionId}
      }
    ) {
      projectV2Item {
        id
      }
    }
  }
  """

  @update_status_field_mutation """
  mutation SymphonyGitHubUpdateProjectStatusField(
    $fieldId: ID!,
    $name: String!,
    $options: [ProjectV2SingleSelectFieldOptionInput!]!
  ) {
    updateProjectV2Field(
      input: {
        fieldId: $fieldId,
        name: $name,
        singleSelectOptions: $options
      }
    ) {
      projectV2Field {
        ... on ProjectV2SingleSelectField {
          id
          name
          options {
            id
            name
          }
        }
      }
    }
  }
  """

  @spec fetch_candidate_issues() :: {:ok, [Issue.t()]} | {:error, term()}
  def fetch_candidate_issues do
    Config.settings!().tracker.active_states
    |> fetch_issues_by_states()
  end

  @spec fetch_issues_by_states([String.t()]) :: {:ok, [Issue.t()]} | {:error, term()}
  def fetch_issues_by_states(states) when is_list(states) do
    requested_states = normalized_status_name_set(states)

    if MapSet.size(requested_states) == 0 do
      {:ok, []}
    else
      fetch_project_items(nil, [], fn project, items ->
        {:ok, normalize_items(project, items, requested_states)}
      end)
    end
  end

  @spec fetch_issue_states_by_ids([String.t()]) :: {:ok, [Issue.t()]} | {:error, term()}
  def fetch_issue_states_by_ids(issue_ids) when is_list(issue_ids) do
    ids =
      issue_ids
      |> Enum.map(&normalize_nonempty_string/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    case ids do
      [] ->
        {:ok, []}

      ids ->
        with {:ok, response} <-
               graphql(@items_by_id_query, %{
                 ids: ids,
                 fieldValueFirst: @field_value_page_size,
                 statusFieldName: tracker_status_field_name()
               }),
             {:ok, nodes} <- decode_nodes_response(response) do
          issue_order_index = issue_order_index(ids)

          issues =
            nodes
            |> Enum.map(&normalize_item(&1, tracker_repository(), nil, open_only?: false))
            |> Enum.reject(&is_nil/1)
            |> sort_issues_by_requested_ids(issue_order_index)

          {:ok, issues}
        end
    end
  end

  @spec create_comment(String.t(), String.t()) :: :ok | {:error, term()}
  def create_comment(project_item_id, body) when is_binary(project_item_id) and is_binary(body) do
    with {:ok, item} <- resolve_project_issue_item(project_item_id),
         {:ok, issue_id} <- issue_content_id(item),
         {:ok, response} <- graphql(@add_comment_mutation, %{subjectId: issue_id, body: body}),
         :ok <- reject_graphql_errors(response),
         comment_id when is_binary(comment_id) <- get_in(response, ["data", "addComment", "commentEdge", "node", "id"]) do
      :ok
    else
      {:error, reason} -> {:error, reason}
      _ -> {:error, :github_comment_create_failed}
    end
  end

  @spec update_issue_state(String.t(), String.t()) :: :ok | {:error, term()}
  def update_issue_state(project_item_id, state_name) when is_binary(project_item_id) and is_binary(state_name) do
    with {:ok, _item} <- resolve_project_issue_item(project_item_id),
         {:ok, project} <- fetch_project_overview(),
         {:ok, field} <- status_field(project),
         {:ok, option} <- status_option(field, state_name),
         {:ok, response} <-
           graphql(@update_status_mutation, %{
             projectId: project["id"],
             itemId: project_item_id,
             fieldId: field["id"],
             optionId: option["id"]
           }),
         :ok <- reject_graphql_errors(response),
         ^project_item_id <- get_in(response, ["data", "updateProjectV2ItemFieldValue", "projectV2Item", "id"]) do
      :ok
    else
      {:error, reason} -> {:error, reason}
      _ -> {:error, :github_project_status_update_failed}
    end
  end

  @spec fetch_project_overview() :: {:ok, map()} | {:error, term()}
  def fetch_project_overview do
    tracker = Config.settings!().tracker

    case graphql(project_overview_query(tracker.owner_type), %{
           owner: tracker.owner,
           number: tracker.project_number,
           fieldFirst: @field_page_size
         }) do
      {:ok, response} -> decode_project_response(response, tracker.owner_type)
      {:error, reason} -> {:error, reason}
    end
  end

  @spec status_normalization_plan() :: {:ok, map()} | {:error, term()}
  def status_normalization_plan do
    with {:ok, project} <- fetch_project_overview(),
         {:ok, field} <- status_field(project) do
      current_options = Map.get(field, "options", [])

      planned_options =
        Enum.map(@target_status_options, fn target ->
          current = find_current_status_option(current_options, target)

          %{
            name: target.name,
            color: target.color,
            existing_id: option_id(current),
            known_id: Map.get(target, :known_id)
          }
        end)

      {:ok, %{project_id: project["id"], field_id: field["id"], options: planned_options}}
    end
  end

  @spec normalize_status_options(keyword()) :: :ok | {:error, term()}
  def normalize_status_options(opts \\ []) when is_list(opts) do
    allow_mutation? = Keyword.get(opts, :allow_mutation, false)

    if allow_mutation? do
      do_normalize_status_options()
    else
      {:error, :github_project_status_normalization_requires_explicit_mutation}
    end
  end

  @doc false
  @spec normalize_item_for_test(map(), String.t() | nil) :: Issue.t() | nil
  def normalize_item_for_test(item, repository) when is_map(item) do
    normalize_item(item, repository, nil)
  end

  @doc false
  @spec normalize_items_for_test(map(), [map()], [String.t()]) :: [Issue.t()]
  def normalize_items_for_test(project, items, states) when is_map(project) and is_list(items) do
    normalize_items(project, items, normalized_status_name_set(states))
  end

  @doc false
  @spec status_field_for_test(map()) :: {:ok, map()} | {:error, term()}
  def status_field_for_test(project) when is_map(project), do: status_field(project)

  @doc false
  @spec status_option_for_test(map(), String.t()) :: {:ok, map()} | {:error, term()}
  def status_option_for_test(field, state_name) when is_map(field), do: status_option(field, state_name)

  defp fetch_project_items(after_cursor, acc_items, decode_fun) when is_function(decode_fun, 2) do
    tracker = Config.settings!().tracker

    with {:ok, response} <-
           graphql(project_items_query(tracker.owner_type), %{
             owner: tracker.owner,
             number: tracker.project_number,
             first: @item_page_size,
             fieldFirst: @field_page_size,
             fieldValueFirst: @field_value_page_size,
             statusFieldName: tracker_status_field_name(),
             after: after_cursor
           }),
         {:ok, project} <- decode_project_response(response, tracker.owner_type),
         {:ok, items, page_info} <- decode_items_page(project) do
      updated_items = Enum.reverse(items, acc_items)

      case next_page_cursor(page_info) do
        {:ok, next_cursor} ->
          fetch_project_items(next_cursor, updated_items, decode_fun)

        :done ->
          decode_fun.(project, Enum.reverse(updated_items))

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  defp decode_project_response(%{"errors" => errors}, _owner_type) when is_list(errors) and errors != [] do
    {:error, {:github_graphql_errors, errors}}
  end

  defp decode_project_response(%{"data" => data}, owner_type) when is_map(data) do
    owner_key = if owner_type == "organization", do: "organization", else: "user"

    case get_in(data, [owner_key, "projectV2"]) do
      project when is_map(project) -> {:ok, project}
      _ -> {:error, :github_project_not_found}
    end
  end

  defp decode_project_response(_response, _owner_type), do: {:error, :github_unknown_payload}

  defp decode_items_page(%{"items" => %{"nodes" => nodes, "pageInfo" => page_info}})
       when is_list(nodes) and is_map(page_info) do
    {:ok, nodes, %{has_next_page: page_info["hasNextPage"] == true, end_cursor: page_info["endCursor"]}}
  end

  defp decode_items_page(_project), do: {:error, :github_unknown_payload}

  defp decode_nodes_response(%{"errors" => errors}) when is_list(errors) and errors != [] do
    {:error, {:github_graphql_errors, errors}}
  end

  defp decode_nodes_response(%{"data" => %{"nodes" => nodes}}) when is_list(nodes), do: {:ok, nodes}
  defp decode_nodes_response(_response), do: {:error, :github_unknown_payload}

  defp next_page_cursor(%{has_next_page: true, end_cursor: cursor}) when is_binary(cursor) and cursor != "",
    do: {:ok, cursor}

  defp next_page_cursor(%{has_next_page: true}), do: {:error, :github_project_missing_end_cursor}
  defp next_page_cursor(_page_info), do: :done

  defp normalize_items(project, items, requested_states) do
    repository = tracker_repository()

    items
    |> Enum.map(&normalize_item(&1, repository, project))
    |> Enum.reject(&is_nil/1)
    |> Enum.filter(&MapSet.member?(requested_states, normalize_name(&1.state)))
  end

  defp normalize_item(item, repository, project, opts \\ [])

  defp normalize_item(%{"isArchived" => true}, _repository, _project, _opts), do: nil

  defp normalize_item(%{"content" => %{"__typename" => "Issue"} = issue} = item, repository, project, opts) do
    with true <- issue_open_or_allowed?(issue, opts),
         true <- repository_match?(issue, repository),
         status when is_binary(status) <- status_value(item, project) do
      %Issue{
        id: item["id"],
        identifier: issue_identifier(issue),
        title: issue["title"],
        description: issue["body"],
        priority: priority_value(item),
        state: canonical_status_name(status) || status,
        branch_name: nil,
        url: issue["url"],
        assignee_id: nil,
        blocked_by: [],
        labels: extract_labels(issue),
        assigned_to_worker: true,
        created_at: parse_datetime(issue["createdAt"]),
        updated_at: parse_datetime(issue["updatedAt"])
      }
    else
      _ -> nil
    end
  end

  defp normalize_item(_item, _repository, _project, _opts), do: nil

  defp issue_open_or_allowed?(%{"state" => "OPEN"}, _opts), do: true
  defp issue_open_or_allowed?(_issue, opts), do: Keyword.get(opts, :open_only?, true) == false

  defp repository_match?(_issue, nil), do: true

  defp repository_match?(%{"repository" => %{"nameWithOwner" => issue_repository}}, repository),
    do: issue_repository == repository

  defp repository_match?(_issue, _repository), do: false

  defp issue_identifier(%{"number" => number}) when is_integer(number), do: "##{number}"
  defp issue_identifier(%{"number" => number}) when is_binary(number), do: "##{number}"
  defp issue_identifier(_issue), do: nil

  defp status_value(item, _project) do
    status_field_name = tracker_status_field_name()

    item
    |> single_select_field_values("statusValue")
    |> Enum.find_value(fn value ->
      if normalize_name(field_name(value)) == normalize_name(status_field_name) do
        value["name"]
      end
    end)
    |> case do
      status when is_binary(status) ->
        status

      _ ->
        nil
    end
  end

  defp priority_value(item) do
    item
    |> single_select_field_values("priorityValue")
    |> Enum.find_value(&priority_field_value/1)
  end

  defp priority_field_value(value) do
    if normalize_name(field_name(value)) == "priority" do
      priority_name_value(value["name"])
    end
  end

  defp priority_name_value(value) do
    case normalize_name(value) do
      "p0" -> 1
      "p1" -> 2
      "p2" -> 3
      _ -> nil
    end
  end

  defp single_select_field_values(item, direct_field_key) when is_map(item) and is_binary(direct_field_key) do
    direct_values =
      case Map.get(item, direct_field_key) do
        %{"name" => name} = value when is_binary(name) -> [value]
        _ -> []
      end

    direct_values ++ fallback_single_select_field_values(item)
  end

  defp fallback_single_select_field_values(%{"fieldValues" => %{"nodes" => nodes}}) when is_list(nodes) do
    Enum.filter(nodes, &match?(%{"name" => name} when is_binary(name), &1))
  end

  defp fallback_single_select_field_values(_item), do: []

  defp field_name(%{"field" => %{"name" => name}}), do: name
  defp field_name(_value), do: nil

  defp extract_labels(%{"labels" => %{"nodes" => labels}}) when is_list(labels) do
    labels
    |> Enum.map(& &1["name"])
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&(String.trim(&1) |> String.downcase()))
  end

  defp extract_labels(_issue), do: []

  defp resolve_project_issue_item(project_item_id) do
    variables = %{
      ids: [project_item_id],
      fieldValueFirst: @field_value_page_size,
      statusFieldName: tracker_status_field_name()
    }

    with {:ok, response} <- graphql(@items_by_id_query, variables),
         {:ok, nodes} <- decode_nodes_response(response) do
      resolve_project_issue_item_from_nodes(nodes)
    end
  end

  defp resolve_project_issue_item_from_nodes(nodes) do
    case nodes do
      [%{"content" => %{"__typename" => "Issue"} = issue} = item | _] ->
        cond do
          issue["state"] != "OPEN" ->
            {:error, :github_project_item_not_open_issue}

          not repository_match?(issue, tracker_repository()) ->
            {:error, :github_project_item_repository_mismatch}

          true ->
            {:ok, item}
        end

      [] ->
        {:error, :github_project_item_not_found}

      [nil | _] ->
        {:error, :github_project_item_not_found}

      _ ->
        {:error, :github_project_item_not_issue}
    end
  end

  defp issue_content_id(%{"content" => %{"id" => issue_id}}) when is_binary(issue_id), do: {:ok, issue_id}
  defp issue_content_id(_item), do: {:error, :github_project_item_not_issue}

  defp status_field(project) when is_map(project) do
    status_field_name = tracker_status_field_name()

    project
    |> project_fields()
    |> Enum.find(fn field ->
      normalize_name(field["name"]) == normalize_name(status_field_name) and is_list(field["options"])
    end)
    |> case do
      nil -> {:error, {:github_project_status_field_not_found, status_field_name}}
      field -> {:ok, field}
    end
  end

  defp status_option(field, state_name) when is_map(field) and is_binary(state_name) do
    requested_status = canonical_status_name(state_name) || state_name

    field
    |> Map.get("options", [])
    |> Enum.find(fn option ->
      option_status = canonical_status_name(option["name"]) || option["name"]
      normalize_name(option_status) == normalize_name(requested_status)
    end)
    |> case do
      nil -> {:error, {:github_project_status_option_not_found, state_name}}
      option -> {:ok, option}
    end
  end

  defp project_fields(%{"fields" => %{"nodes" => nodes}}) when is_list(nodes), do: nodes
  defp project_fields(_project), do: []

  defp do_normalize_status_options do
    with {:ok, project} <- fetch_project_overview(),
         {:ok, field} <- status_field(project),
         :ok <- verify_status_normalization_preflight(project, field),
         {:ok, response} <-
           graphql(@update_status_field_mutation, %{
             fieldId: field["id"],
             name: tracker_status_field_name(),
             options: status_option_inputs(field)
           }),
         :ok <- reject_graphql_errors(response),
         updated_field when is_map(updated_field) <- get_in(response, ["data", "updateProjectV2Field", "projectV2Field"]) do
      verify_target_statuses(updated_field)
    else
      {:error, reason} -> {:error, reason}
      _ -> {:error, :github_project_status_normalization_failed}
    end
  end

  defp verify_status_normalization_preflight(%{"id" => project_id}, %{"id" => field_id} = field) do
    cond do
      project_id != "PVT_kwHOACjp6c4BWXbo" ->
        {:error, {:github_project_status_preflight_mismatch, :project_id, project_id}}

      field_id != "PVTSSF_lAHOACjp6c4BWXbozhRsYEQ" ->
        {:error, {:github_project_status_preflight_mismatch, :field_id, field_id}}

      unknown_status_options(field) != [] ->
        {:error, {:github_project_status_preflight_unknown_options, unknown_status_options(field)}}

      not known_status_ids_present?(field) ->
        {:error, :github_project_status_preflight_option_ids_mismatch}

      true ->
        :ok
    end
  end

  defp known_status_ids_present?(field) do
    current_ids =
      field
      |> Map.get("options", [])
      |> Enum.map(& &1["id"])
      |> MapSet.new()

    @target_status_options
    |> Enum.map(&Map.get(&1, :known_id))
    |> Enum.reject(&is_nil/1)
    |> Enum.all?(&MapSet.member?(current_ids, &1))
  end

  defp unknown_status_options(field) do
    known_names =
      @target_status_options
      |> Enum.flat_map(fn target -> [target.name | Map.get(target, :aliases, [])] end)
      |> Enum.map(&normalize_name/1)
      |> MapSet.new()

    field
    |> Map.get("options", [])
    |> Enum.map(& &1["name"])
    |> Enum.filter(&is_binary/1)
    |> Enum.reject(&(normalize_name(&1) in known_names))
  end

  defp verify_target_statuses(field) do
    current_statuses =
      field
      |> Map.get("options", [])
      |> Enum.map(&normalize_name(&1["name"]))
      |> MapSet.new()

    missing =
      @target_status_options
      |> Enum.map(&normalize_name(&1.name))
      |> Enum.reject(&MapSet.member?(current_statuses, &1))

    if missing == [] do
      :ok
    else
      {:error, {:github_project_status_normalization_missing_options, missing}}
    end
  end

  defp status_option_inputs(field) when is_map(field) do
    current_options = Map.get(field, "options", [])

    Enum.map(@target_status_options, fn option ->
      current_option = find_current_status_option(current_options, option)

      option_input = %{
        name: option.name,
        color: option.color,
        description: ""
      }

      case option_id(current_option) do
        nil -> option_input
        id -> Map.put(option_input, :id, id)
      end
    end)
  end

  defp find_current_status_option(options, target) when is_list(options) and is_map(target) do
    known_id = Map.get(target, :known_id)
    aliases = Map.get(target, :aliases, [])

    Enum.find(options, fn option ->
      (is_binary(known_id) and option["id"] == known_id) or
        normalize_name(option["name"]) in Enum.map(aliases, &normalize_name/1)
    end)
  end

  defp option_id(%{"id" => id}) when is_binary(id), do: id
  defp option_id(_option), do: nil

  defp canonical_status_name(value) do
    normalized = normalize_name(value)

    Enum.find_value(@target_status_options, fn target ->
      aliases = [target.name | Map.get(target, :aliases, [])]

      if normalized in Enum.map(aliases, &normalize_name/1) do
        target.name
      end
    end)
  end

  defp reject_graphql_errors(%{"errors" => errors}) when is_list(errors) and errors != [],
    do: {:error, {:github_graphql_errors, errors}}

  defp reject_graphql_errors(_response), do: :ok

  defp graphql(query, variables), do: client_module().graphql(query, variables)

  defp client_module, do: Application.get_env(:symphony_elixir, :github_client_module, Client)

  defp project_items_query("organization"), do: @organization_project_items_query
  defp project_items_query(_owner_type), do: @user_project_items_query

  defp project_overview_query("organization"), do: @organization_project_overview_query
  defp project_overview_query(_owner_type), do: @user_project_overview_query

  defp tracker_repository do
    Config.settings!().tracker.repository
    |> normalize_nonempty_string()
  end

  defp tracker_status_field_name do
    case normalize_nonempty_string(Config.settings!().tracker.status_field) do
      nil -> "Status"
      status_field -> status_field
    end
  end

  defp issue_order_index(ids) when is_list(ids), do: ids |> Enum.with_index() |> Map.new()

  defp sort_issues_by_requested_ids(issues, issue_order_index) do
    fallback_index = map_size(issue_order_index)

    Enum.sort_by(issues, fn
      %Issue{id: id} -> Map.get(issue_order_index, id, fallback_index)
      _ -> fallback_index
    end)
  end

  defp normalized_status_name_set(values) when is_list(values) do
    values
    |> Enum.map(&(canonical_status_name(&1) || &1))
    |> Enum.map(&normalize_name/1)
    |> Enum.reject(&(&1 == ""))
    |> MapSet.new()
  end

  defp normalize_name(value) when is_binary(value), do: value |> String.trim() |> String.downcase()
  defp normalize_name(value) when is_atom(value), do: value |> Atom.to_string() |> normalize_name()
  defp normalize_name(value) when is_integer(value), do: value |> Integer.to_string() |> normalize_name()
  defp normalize_name(_value), do: ""

  defp normalize_nonempty_string(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp normalize_nonempty_string(_value), do: nil

  defp parse_datetime(nil), do: nil

  defp parse_datetime(raw) when is_binary(raw) do
    case DateTime.from_iso8601(raw) do
      {:ok, dt, _offset} -> dt
      _ -> nil
    end
  end

  defp parse_datetime(_raw), do: nil
end

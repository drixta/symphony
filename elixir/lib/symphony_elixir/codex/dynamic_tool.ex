defmodule SymphonyElixir.Codex.DynamicTool do
  @moduledoc """
  Executes client-side tool calls requested by Codex app-server turns.
  """

  alias SymphonyElixir.GitHub.Client, as: GitHubClient
  alias SymphonyElixir.Linear.Client, as: LinearClient

  @linear_graphql_tool "linear_graphql"
  @linear_graphql_description """
  Execute a raw GraphQL query or mutation against Linear using Symphony's configured auth.
  """
  @github_graphql_tool "github_graphql"
  @github_graphql_description """
  Execute a raw GraphQL query or mutation against GitHub using Symphony's configured tracker auth.
  """
  @graphql_input_schema %{
    "type" => "object",
    "additionalProperties" => false,
    "required" => ["query"],
    "properties" => %{
      "query" => %{
        "type" => "string",
        "description" => "GraphQL query or mutation document to execute."
      },
      "variables" => %{
        "type" => ["object", "null"],
        "description" => "Optional GraphQL variables object.",
        "additionalProperties" => true
      }
    }
  }
  @tool_configs %{
    @linear_graphql_tool => %{
      client_opt: :linear_client,
      default_client: &LinearClient.graphql/3,
      service: "Linear",
      missing_auth: :missing_linear_api_token,
      status_error: :linear_api_status,
      request_error: :linear_api_request
    },
    @github_graphql_tool => %{
      client_opt: :github_client,
      default_client: &GitHubClient.graphql/3,
      service: "GitHub",
      missing_auth: :missing_github_api_token,
      status_error: :github_api_status,
      request_error: :github_api_request
    }
  }

  @spec execute(String.t() | nil, term(), keyword()) :: map()
  def execute(tool, arguments, opts \\ []) do
    case tool do
      @linear_graphql_tool ->
        execute_graphql_tool(@linear_graphql_tool, arguments, opts)

      @github_graphql_tool ->
        execute_graphql_tool(@github_graphql_tool, arguments, opts)

      other ->
        failure_response(%{
          "error" => %{
            "message" => "Unsupported dynamic tool: #{inspect(other)}.",
            "supportedTools" => supported_tool_names()
          }
        })
    end
  end

  @spec tool_specs() :: [map()]
  def tool_specs do
    [
      %{
        "name" => @linear_graphql_tool,
        "description" => @linear_graphql_description,
        "inputSchema" => @graphql_input_schema
      },
      %{
        "name" => @github_graphql_tool,
        "description" => @github_graphql_description,
        "inputSchema" => @graphql_input_schema
      }
    ]
  end

  defp execute_graphql_tool(tool, arguments, opts) do
    config = Map.fetch!(@tool_configs, tool)
    client = Keyword.get(opts, config.client_opt, config.default_client)

    with {:ok, query, variables} <- normalize_graphql_arguments(arguments),
         {:ok, response} <- client.(query, variables, []) do
      graphql_response(response)
    else
      {:error, reason} ->
        failure_response(tool_error_payload(reason, tool, config))
    end
  end

  defp normalize_graphql_arguments(arguments) when is_binary(arguments) do
    case String.trim(arguments) do
      "" -> {:error, :missing_query}
      query -> {:ok, query, %{}}
    end
  end

  defp normalize_graphql_arguments(arguments) when is_map(arguments) do
    case normalize_query(arguments) do
      {:ok, query} ->
        case normalize_variables(arguments) do
          {:ok, variables} ->
            {:ok, query, variables}

          {:error, reason} ->
            {:error, reason}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp normalize_graphql_arguments(_arguments), do: {:error, :invalid_arguments}

  defp normalize_query(arguments) do
    case Map.get(arguments, "query") || Map.get(arguments, :query) do
      query when is_binary(query) ->
        case String.trim(query) do
          "" -> {:error, :missing_query}
          trimmed -> {:ok, trimmed}
        end

      _ ->
        {:error, :missing_query}
    end
  end

  defp normalize_variables(arguments) do
    case Map.get(arguments, "variables") || Map.get(arguments, :variables) || %{} do
      variables when is_map(variables) -> {:ok, variables}
      _ -> {:error, :invalid_variables}
    end
  end

  defp graphql_response(response) do
    success =
      case response do
        %{"errors" => errors} when is_list(errors) and errors != [] -> false
        %{errors: errors} when is_list(errors) and errors != [] -> false
        _ -> true
      end

    dynamic_tool_response(success, encode_payload(response))
  end

  defp failure_response(payload) do
    dynamic_tool_response(false, encode_payload(payload))
  end

  defp dynamic_tool_response(success, output) when is_boolean(success) and is_binary(output) do
    %{
      "success" => success,
      "output" => output,
      "contentItems" => [
        %{
          "type" => "inputText",
          "text" => output
        }
      ]
    }
  end

  defp encode_payload(payload) when is_map(payload) or is_list(payload) do
    Jason.encode!(payload, pretty: true)
  end

  defp encode_payload(payload), do: inspect(payload)

  defp tool_error_payload(:missing_query, tool, _config) do
    %{
      "error" => %{
        "message" => "`#{tool}` requires a non-empty `query` string."
      }
    }
  end

  defp tool_error_payload(:invalid_arguments, tool, _config) do
    %{
      "error" => %{
        "message" => "`#{tool}` expects either a GraphQL query string or an object with `query` and optional `variables`."
      }
    }
  end

  defp tool_error_payload(:invalid_variables, tool, _config) do
    %{
      "error" => %{
        "message" => "`#{tool}.variables` must be a JSON object when provided."
      }
    }
  end

  defp tool_error_payload(reason, _tool, %{missing_auth: reason, service: "Linear"}) do
    %{
      "error" => %{
        "message" => "Symphony is missing Linear auth. Set `linear.api_key` in `WORKFLOW.md` or export `LINEAR_API_KEY`."
      }
    }
  end

  defp tool_error_payload(reason, _tool, %{missing_auth: reason, service: "GitHub"}) do
    %{
      "error" => %{
        "message" => "Symphony is missing GitHub auth. Export `GH_TOKEN` or configure a GitHub Projects tracker with `tracker.api_key` before using `github_graphql`."
      }
    }
  end

  defp tool_error_payload({status_error, status}, _tool, %{status_error: status_error, service: service}) do
    %{
      "error" => %{
        "message" => "#{service} GraphQL request failed with HTTP #{status}.",
        "status" => status
      }
    }
  end

  defp tool_error_payload({request_error, reason}, _tool, %{request_error: request_error, service: service}) do
    %{
      "error" => %{
        "message" => "#{service} GraphQL request failed before receiving a successful response.",
        "reason" => inspect(reason)
      }
    }
  end

  defp tool_error_payload(reason, _tool, %{service: service}) do
    %{
      "error" => %{
        "message" => "#{service} GraphQL tool execution failed.",
        "reason" => inspect(reason)
      }
    }
  end

  defp supported_tool_names do
    Enum.map(tool_specs(), & &1["name"])
  end
end

defmodule SymphonyElixir.GitHub.Client do
  @moduledoc """
  Minimal GitHub GraphQL client for the dynamic `github_graphql` tool.
  """

  require Logger
  alias SymphonyElixir.Config

  @endpoint "https://api.github.com/graphql"
  @max_error_body_log_bytes 1_000

  @spec graphql(String.t(), map(), keyword()) :: {:ok, map()} | {:error, term()}
  def graphql(query, variables \\ %{}, opts \\ [])
      when is_binary(query) and is_map(variables) and is_list(opts) do
    payload = %{"query" => query, "variables" => variables}
    request_fun = Keyword.get(opts, :request_fun, &post_graphql_request/2)

    with {:ok, headers} <- graphql_headers(),
         {:ok, %{status: 200, body: body}} <- request_fun.(payload, headers) do
      {:ok, body}
    else
      {:error, :missing_github_api_token} ->
        {:error, :missing_github_api_token}

      {:ok, response} ->
        Logger.error("GitHub GraphQL request failed status=#{response.status} body=#{summarize_error_body(response[:body])}")
        {:error, {:github_api_status, response.status}}

      {:error, reason} ->
        Logger.error("GitHub GraphQL request failed: #{inspect(reason)}")
        {:error, {:github_api_request, reason}}
    end
  end

  defp graphql_headers do
    tracker = Config.settings!().tracker
    token = github_token(tracker)

    case token do
      nil ->
        {:error, :missing_github_api_token}

      token ->
        {:ok,
         [
           {"Authorization", "Bearer #{token}"},
           {"Content-Type", "application/json"}
         ]}
    end
  end

  defp github_token(%{kind: "github_projects", api_key: api_key}) do
    normalize_token(api_key) || normalize_token(System.get_env("GH_TOKEN"))
  end

  defp github_token(_tracker), do: normalize_token(System.get_env("GH_TOKEN"))

  defp normalize_token(token) when is_binary(token) do
    case String.trim(token) do
      "" -> nil
      normalized -> normalized
    end
  end

  defp normalize_token(_token), do: nil

  defp post_graphql_request(payload, headers) do
    Req.post(@endpoint,
      headers: headers,
      json: payload,
      connect_options: [timeout: 30_000]
    )
  end

  defp summarize_error_body(body) when is_binary(body) do
    body
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
    |> truncate_error_body()
    |> inspect()
  end

  defp summarize_error_body(body) do
    body
    |> inspect(limit: 20, printable_limit: @max_error_body_log_bytes)
    |> truncate_error_body()
  end

  defp truncate_error_body(body) when is_binary(body) do
    if byte_size(body) > @max_error_body_log_bytes do
      binary_part(body, 0, @max_error_body_log_bytes) <> "...<truncated>"
    else
      body
    end
  end
end

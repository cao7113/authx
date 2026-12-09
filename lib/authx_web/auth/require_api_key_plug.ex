defmodule AuthxWeb.Auth.RequireApiKeyPlug do
  @moduledoc """
  Enforces API access rules after `AshAuthentication.Strategy.ApiKey.Plug`.

  - No actor on a data route: 401 (`required?: false` is used so the OpenAPI
    document stays readable without a key).
  - Actor resolved by an API key but without active developer access: 403.

  The developer check is temporary for the first API surface, which only
  exposes client management. A later non-developer API must replace it with
  per-route authorization.
  """

  import Plug.Conn

  alias Authx.Accounts.User
  alias Authx.Developers

  def init(opts), do: Keyword.get(opts, :public_paths, [])

  def call(conn, public_paths) do
    cond do
      public_path?(conn.request_path, public_paths) ->
        conn

      is_nil(conn.assigns[:current_user]) ->
        error(conn, 401, "unauthorized", "A valid API key is required.")

      developer?(conn.assigns[:current_user]) ->
        conn

      true ->
        error(conn, 403, "forbidden", "Developer access is required.")
    end
  end

  defp developer?(%User{} = user), do: Developers.active_developer_user?(user)
  defp developer?(_), do: false

  defp public_path?(path, public_paths) do
    Enum.any?(public_paths, &String.ends_with?(path, &1))
  end

  defp error(conn, status, code, detail) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(
      status,
      Jason.encode!(%{errors: [%{status: to_string(status), code: code, detail: detail}]})
    )
    |> halt()
  end
end

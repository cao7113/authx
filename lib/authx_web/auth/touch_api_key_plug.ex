defmodule AuthxWeb.Auth.TouchApiKeyPlug do
  @moduledoc """
  Updates an API key's `last_used_at` after a successful authentication.

  `Authx.Accounts.ApiKeys.touch_api_key/1` throttles the write, so this plug is safe to
  run on every request.
  """

  alias Authx.Accounts.ApiKey
  alias Authx.Accounts.User

  def init(opts), do: opts

  def call(conn, _opts) do
    case conn.assigns[:current_user] do
      %User{__metadata__: %{api_key: %ApiKey{} = api_key}} ->
        Authx.Accounts.ApiKeys.touch_api_key(api_key)

      _ ->
        :ok
    end

    conn
  end
end

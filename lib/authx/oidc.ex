defmodule Authx.Oidc do
  @doc """
  NOTE:
  - redirect_uri config http://localhost:4000/auth in this app (but http://localhost:4000/auth/user/github/callback in Github settings page!)
  """
  def github_config do
    [:client_id, :client_secret, :redirect_uri]
    |> Enum.map(fn k ->
      {k, Application.get_env(:authx, "github_#{k}" |> String.to_atom())}
    end)
  end
end

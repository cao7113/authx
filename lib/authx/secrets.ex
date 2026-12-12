defmodule Authx.Secrets do
  use AshAuthentication.Secret

  @user_resource Authx.Accounts.User

  def secret_for(
        [:authentication, :tokens, :signing_secret],
        Authx.Accounts.User,
        _opts,
        _context
      ) do
    Application.fetch_env(:authx, :token_signing_secret)
  end

  def secret_for(
        [:authentication, :strategies, s, key],
        @user_resource,
        _opts,
        _context
      ) do
    with {:ok, strategy} <- user_strategy_config(s),
         secret <- Keyword.get(strategy, key) do
      {:ok, secret}
    else
      _ ->
        {:error,
         "Secret not found for strategy #{s} and key #{key} in config: [:authx, :strategies]"}
    end
  end

  def secret_for([k], Authx.Oauth.Server, _opts, _context)
      when k in [:issuer_url, :resource_url] do
    {:ok, oauth2_server_url()}
  end

  def secret_for([:oidc_resource_url], Authx.Oauth.Server, _opts, _context) do
    {:ok, oauth2_server_url() <> "/oidc/userinfo"}
  end

  def secret_for([:signing_secret], Authx.Oauth.Server, _opts, _context) do
    if ss = System.get_env("OAUTH2_SERVER_SIGNING_SECRET") do
      if String.length(ss) < 32 do
        raise "OAUTH2_SERVER_SIGNING_SECRET must be at least 32 characters long"
      end

      {:ok, ss}
    else
      # fallback
      Application.fetch_env(:authx, :token_signing_secret)
    end
  end

  def secret_for([k], Authx.Oauth.Server, _opts, _context) do
    with {:ok, config} <- oauth2_server_config() do
      Keyword.fetch(config, k)
    end
  end

  @doc """
  Fetch app strategy config

  NOTE:
  - redirect_uri
    http://localhost:4000/auth in this app
    http://localhost:4000/auth/user/github/callback in Github settings page!
  """
  def user_strategy_config(s \\ :github) do
    with {:ok, strategies} <- Application.fetch_env(:authx, :strategies),
         strategy when not is_nil(strategy) <- Keyword.get(strategies, s) do
      {:ok, strategy}
    else
      _ ->
        {:error, "Secrets not found for strategy #{s} in config: [:authx, :strategies]"}
    end
  end

  def oauth2_server_config do
    with {:ok, config} <- Application.fetch_env(:authx, :oauth2_server) do
      {:ok, config}
    else
      _ ->
        {:error, "OAuth2 server config not found in config: [:authx, :oauth2_server]"}
    end
  end

  def oauth2_server_url do
    System.get_env("OAUTH2_SERVER_URL", AuthxWeb.Endpoint.url())
  end
end

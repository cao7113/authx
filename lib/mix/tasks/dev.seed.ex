defmodule Mix.Tasks.Dev.Seed do
  use Mix.Task

  alias Authx.Accounts
  alias Authx.Ops

  @shortdoc "Seeds users and local OIDC clients"

  @moduledoc """
  Creates or updates the local development user and administrator, grants the
  administrator developer access, and registers the local OIDC clients owned by
  that developer.

  The seed values come from `config :authx` in `config/dev.exs`:

    * `:dev_login_defaults` — administrator email, regular user email and the
      shared development password.
    * `:demo_client_app` — demo client id, name and default redirect URI.
    * `:foo_client_app` — foo client id, name and default redirect URI.
    * `:eim_client_app` — Eim web client id, name and default redirect URI.
    * `:eim_extension_client_app` — Eim browser extension client id, name and
      default redirect URIs.

  Every configured client always uses its fixed id, so local demo applications
  can be configured once. A client's redirect URI can be overridden at runtime
  with its `:callback_env` variable (for example `AUTHX_DEMO_CALLBACK`,
  `AUTHX_FOO_CALLBACK`, `AUTHX_EIM_CALLBACK` or
  `AUTHX_EIM_EXTENSION_CALLBACK`). Clients may configure either a single
  `:redirect_uri` or a `:redirect_uris` list.

  This task is only available in the dev environment. It resets both users'
  passwords to the development fixture.
  """

  @requirements ["app.start"]

  @impl Mix.Task
  def run(_args) do
    unless Mix.env() == :dev do
      Mix.raise("mix dev.seed can only be run in the dev environment")
    end

    %{email: admin_email, user_email: user_email, password: password} =
      Application.fetch_env!(:authx, :dev_login_defaults)

    admin_user =
      case Ops.ensure_new_admin_user(admin_email, password) do
        {:ok, user} -> user
        {:error, reason} -> Mix.raise("Could not register administrator: #{inspect(reason)}")
      end

    register_and_confirm_user(user_email, password, admin_user)

    _developer = ensure_developer!(admin_user)
    clients = Enum.map(client_configs(), &ensure_client!(admin_user, &1))

    Mix.shell().info("#{admin_email}(admin + developer) is ready.\n")

    Mix.shell().info(
      Enum.map_join(clients, "\n", fn client ->
        "AUTHX_CLIENT_ID=#{client.id} (#{client.client_name})"
      end)
    )
  end

  defp ensure_developer!(admin_user) do
    case Ops.bootstrap_developer(admin_user, admin_user) do
      {:ok, developer} -> developer
      {:error, reason} -> Mix.raise("Could not grant developer access: #{inspect(reason)}")
    end
  end

  defp ensure_client!(developer_user, config) do
    redirect_uris =
      case System.get_env(callback_env(config)) do
        nil -> Map.get(config, :redirect_uris) || config.redirect_uri
        redirect_uri -> redirect_uri
      end

    case Ops.ensure_client(developer_user, config.client_name, redirect_uris,
           force_client_id: config.client_id
         ) do
      {:ok, client} ->
        client

      {:error, reason} ->
        Mix.raise(
          "Could not ensure the client #{config.client_id}: #{inspect(reason)}; " <>
            "inspect or delete it before re-running `mix dev.seed`"
        )
    end
  end

  defp client_configs do
    [:demo_client_app, :foo_client_app, :eim_client_app, :eim_extension_client_app]
    |> Enum.flat_map(fn key ->
      case Application.fetch_env(:authx, key) do
        {:ok, config} -> [config]
        :error -> []
      end
    end)
  end

  defp callback_env(config), do: Map.get(config, :callback_env, "AUTHX_DEMO_CALLBACK")

  def register_and_confirm_user(user_email, password, admin_user) do
    case Accounts.register_user(user_email, password) do
      {:ok, user} ->
        case Ops.manual_confirm(user, admin_user) do
          {:ok, user} ->
            Mix.shell().info("Development user #{user.email} registered and confirmed")

          {:error, reason} ->
            Mix.raise("Could not confirm development user: #{inspect(reason)}")
        end

      {:error, reason} ->
        Mix.raise("Could not register development user: #{inspect(reason)}")
    end
  end
end

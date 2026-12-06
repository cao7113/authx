defmodule Mix.Tasks.Dev.Oauth do
  use Mix.Task

  alias Authx.Ops
  alias Authx.Admins

  @shortdoc "Seeds developer and OIDC clients"

  @requirements ["app.start"]

  @impl Mix.Task
  def run(_args) do
    unless Mix.env() == :dev do
      Mix.raise("mix dev.oauth can only be run in the dev environment")
    end

    admin_user = Admins.master()
    _developer = ensure_developer!(admin_user)
    client_configs = Application.fetch_env!(:authx, :client_apps)
    clients = Enum.map(client_configs, &ensure_client!(admin_user, &1))

    Mix.shell().info("#{admin_user.email}(developer) is ready.\n")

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
            "inspect or delete it before re-running `mix dev.oauth`"
        )
    end
  end

  defp callback_env(config), do: Map.get(config, :callback_env, "AUTHX_DEMO_CALLBACK")
end

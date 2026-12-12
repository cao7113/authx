defmodule Mix.Tasks.Dev.Developer do
  use Mix.Task

  alias Authx.Ops
  alias Authx.Admins

  @shortdoc "Seeds developer and a fixed dev API key"
  @requirements ["app.start"]

  @impl Mix.Task
  def run(_args) do
    unless Mix.env() == :dev do
      Mix.raise("mix dev.developer can only be run in the dev environment")
    end

    admin_user = Admins.master()
    _developer = ensure_developer!(admin_user)
    {api_key, plaintext_api_key} = Ops.ensure_fixed_api_key(admin_user)

    Mix.shell().info("""
    ## #{admin_user.email}(developer) is ready.

    Fixed developer API key (id = #{api_key.id}, name = #{inspect(api_key.name)}):
      AUTHX_API_KEY = #{plaintext_api_key}

    Use it as `Authorization: Bearer $AUTHX_API_KEY` against /api/v1.
    """)
  end

  defp ensure_developer!(admin_user) do
    case Ops.bootstrap_developer(admin_user, admin_user) do
      {:ok, developer} -> developer
      {:error, reason} -> Mix.raise("Could not grant developer access: #{inspect(reason)}")
    end
  end
end

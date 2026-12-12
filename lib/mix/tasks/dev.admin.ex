defmodule Mix.Tasks.Dev.Admin do
  use Mix.Task

  alias Authx.Ops
  alias Authx.Admins

  @shortdoc "Seeds admin user"
  @requirements ["app.start"]

  @impl Mix.Task
  def run(_args) do
    unless Mix.env() == :dev do
      Mix.raise("mix dev.admin can only be run in the dev environment")
    end

    dev_password = Application.get_env(:authx, :dev_password, "password123456")

    Admins.master_email()
    |> Ops.ensure_new_admin_user(dev_password)
    |> case do
      {:ok, admin_user} ->
        Mix.shell().info("#{admin_user.email}(Admin) is ready.\n")

      {:error, reason} ->
        Mix.raise("Could not register administrator: #{inspect(reason)}")
    end
  end
end

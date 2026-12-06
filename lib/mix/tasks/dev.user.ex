defmodule Mix.Tasks.Dev.User do
  use Mix.Task

  alias Authx.Accounts
  alias Authx.Ops
  alias Authx.Admins

  @shortdoc "Seeds dev user"
  @requirements ["app.start"]
  @password "password123456"

  @impl Mix.Task
  def run(_args) do
    unless Mix.env() == :dev do
      Mix.raise("mix dev.user can only be run in the dev environment")
    end

    # todo input
    user_email = "dev@l.h"

    admin_user = Admins.master()

    case Accounts.register_user(user_email, @password) do
      {:ok, user} ->
        case Ops.manual_confirm(user, admin_user) do
          {:ok, user} ->
            Mix.shell().info("Dev user #{user.email} registered and confirmed")

          {:error, reason} ->
            Mix.raise("Could not confirm development user: #{inspect(reason)}")
        end

      {:error, reason} ->
        Mix.raise("Could not register development user: #{inspect(reason)}")
    end
  end
end

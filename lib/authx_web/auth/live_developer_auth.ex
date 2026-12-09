defmodule AuthxWeb.Auth.LiveDeveloperAuth do
  @moduledoc """
  LiveView `on_mount` guard for the developer console.

  Runs once when the LiveView mounts. Write actions still re-check the
  developer status through the resource policies (`ActiveDeveloper`), so a
  developer suspended while a console page is open cannot keep managing
  clients.
  """

  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView

  alias Authx.Accounts.User
  alias Authx.Developers.Developer
  alias AuthxWeb.Auth.DeveloperHelper

  def on_mount(:developer_required, _params, _session, socket) do
    case socket.assigns[:current_user] do
      %User{} = user ->
        case DeveloperHelper.developer(user) do
          %Developer{status: :active} = developer ->
            {:cont, assign(socket, :current_developer, developer)}

          _ ->
            {:halt,
             socket
             |> put_flash(:error, "你需要有效的开发者权限才能进入控制台。")
             |> redirect(to: DeveloperHelper.unauthorized_path())}
        end

      _ ->
        {:halt, redirect(socket, to: "/sign-in")}
    end
  end
end

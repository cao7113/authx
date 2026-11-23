defmodule AuthxWeb.Auth.LiveAdminAuth do
  import Phoenix.LiveView

  def on_mount(:oban, _params, session, socket) do
    authorize(session["user"], socket)
  end

  def on_mount(:ash_admin, _params, _session, socket) do
    authorize(socket.assigns[:current_user], socket)
  end

  def on_mount(:user, _params, _session, socket) do
    authorize(socket.assigns[:current_user], socket)
  end

  defp authorize(user, socket) do
    if AuthxWeb.Auth.AdminHelper.admin?(user) do
      {:cont, socket}
    else
      {:halt, redirect(socket, to: AuthxWeb.Auth.AdminHelper.unauthorized_path())}
    end
  end
end

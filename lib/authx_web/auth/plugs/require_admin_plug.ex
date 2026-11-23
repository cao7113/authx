defmodule AuthxWeb.Auth.RequireAdminPlug do
  import Plug.Conn
  import Phoenix.Controller, only: [redirect: 2]

  require Logger

  def init(opts), do: opts

  def call(conn, _opts) do
    user = conn.assigns[:current_user]

    if user do
      if AuthxWeb.Auth.AdminHelper.admin?(user) do
        conn
      else
        Logger.warning("user #{user.email} attempt access /admin")
        conn |> redirect(to: "/sign-in") |> halt()
      end
    else
      Logger.warning("Forbidden: no user present access /admin")
      conn |> redirect(to: "/") |> halt()
    end
  end
end

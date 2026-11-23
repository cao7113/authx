defmodule AuthxWeb.Auth.ObanResolver do
  @behaviour Oban.Web.Resolver

  @impl true
  def resolve_user(%{assigns: %{current_user: %Authx.Accounts.User{id: id}}}), do: %{id: id}
  def resolve_user(_conn), do: nil

  @impl true
  def resolve_access(%{id: id}) do
    if AuthxWeb.Auth.AdminHelper.admin?(id),
      do: :all,
      else: {:forbidden, AuthxWeb.Auth.AdminHelper.unauthorized_path()}
  end

  def resolve_access(_), do: {:forbidden, AuthxWeb.Auth.AdminHelper.unauthorized_path()}
end

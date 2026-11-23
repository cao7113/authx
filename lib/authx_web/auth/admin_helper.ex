defmodule AuthxWeb.Auth.AdminHelper do
  @moduledoc """
  Web-layer helper for administrator access.

  This module keeps Web integrations independent from the `Authx.Admins`
  context while leaving administrator business rules in that context.
  """

  alias Authx.Accounts.User

  def admin?(%User{} = user), do: Authx.Admins.admin?(user)
  def admin?(_), do: false

  def unauthorized_path, do: "/"
end

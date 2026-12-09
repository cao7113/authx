defmodule AuthxWeb.Auth.DeveloperHelper do
  @moduledoc """
  Web-layer helper for developer access.

  Keeps Web integrations independent from the `Authx.Developers` context while
  leaving developer business rules in that context. A developer record is only
  considered active when its `status` is `:active`.
  """

  alias Authx.Accounts.User
  alias Authx.Developers.Developer

  def developer?(%User{} = user) do
    case developer(user) do
      %Developer{status: :active} -> true
      _ -> false
    end
  end

  def developer?(_), do: false

  def developer(%User{} = user), do: Authx.Developers.get_developer_by_user_ref(user)
  def developer(_), do: nil

  def unauthorized_path, do: "/"
end

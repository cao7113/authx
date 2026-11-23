defmodule Authx.Admins.Checks.AdminCheck do
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_opts), do: "the actor is a current administrator"

  @impl true
  def match?(%Authx.Accounts.User{id: _id} = actor, _context, _opts),
    do: Authx.Admins.admin?(actor)

  def match?(_, _, _), do: false
end

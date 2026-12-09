defmodule Authx.Accounts.Changes.SetApiKeyOwnerFromActor do
  @moduledoc """
  Sets an API key's `user_id` from the authenticated actor.

  `user_id` is never accepted as input, so callers cannot create a key for
  someone else.
  """

  use Ash.Resource.Change

  alias Authx.Accounts.User

  @impl true
  def change(changeset, _opts, %{actor: %User{id: user_id}}) do
    Ash.Changeset.force_change_attribute(changeset, :user_id, user_id)
  end

  def change(changeset, _opts, _context) do
    Ash.Changeset.add_error(changeset,
      field: :user_id,
      message: "an authenticated user must create the API key"
    )
  end
end

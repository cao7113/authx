defmodule Authx.Accounts.Changes.TouchApiKey do
  @moduledoc """
  Stamps `last_used_at` after a successful API key authentication.

  The caller throttles this update so not every request writes to the database.
  """

  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, _context) do
    Ash.Changeset.force_change_attribute(changeset, :last_used_at, DateTime.utc_now())
  end
end

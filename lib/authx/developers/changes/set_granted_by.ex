defmodule Authx.Developers.Changes.SetGrantedBy do
  @moduledoc """
  Sets the granting administrator and the initial developer status.
  """

  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, %{actor: actor}) do
    changeset
    |> Ash.Changeset.force_change_attribute(:status, :active)
    |> set_granted_by(actor)
  end

  defp set_granted_by(changeset, %{id: actor_id}),
    do: Ash.Changeset.force_change_attribute(changeset, :granted_by_user_id, actor_id)

  defp set_granted_by(changeset, _actor), do: changeset
end

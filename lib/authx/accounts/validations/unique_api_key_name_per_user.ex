defmodule Authx.Accounts.Validations.UniqueApiKeyNamePerUser do
  @moduledoc """
  Rejects a second API key with the same name for one user.

  Revoked keys stay in the list, so reusing a name would make two entries
  indistinguishable. The database enforces the same rule with a unique index
  on `(user_id, name)`; checking first keeps the error on `name`, where the
  console can show it.
  """

  use Ash.Resource.Validation

  require Ash.Query

  alias Authx.Accounts.ApiKey

  @impl true
  def validate(changeset, _opts, _context) do
    with name when not is_nil(name) <- Ash.Changeset.get_attribute(changeset, :name),
         user_id when not is_nil(user_id) <- Ash.Changeset.get_attribute(changeset, :user_id) do
      ApiKey
      |> Ash.Query.filter(user_id == ^user_id and name == ^name)
      |> exclude_self(changeset)
      |> Ash.read_one(authorize?: false)
      |> case do
        {:ok, nil} ->
          :ok

        {:ok, _api_key} ->
          {:error, field: :name, message: "already has an API key with this name"}

        {:error, _error} ->
          :ok
      end
    else
      _ -> :ok
    end
  end

  defp exclude_self(query, changeset) do
    case Ash.Changeset.get_attribute(changeset, :id) do
      nil -> query
      id -> Ash.Query.filter(query, id != ^id)
    end
  end
end

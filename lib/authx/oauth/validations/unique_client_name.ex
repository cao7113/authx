defmodule Authx.Oauth.Validations.UniqueClientName do
  @moduledoc """
  Rejects a second client with the same name under one developer.

  The database enforces the same rule with a unique index, but its constraint
  error points at `developer_id`, a field the console and JSON:API never
  expose. Checking first keeps the error on `client_name`, where a form can
  show it. A concurrent duplicate that slips past this check is still rejected
  by the index.
  """

  use Ash.Resource.Validation

  require Ash.Query

  alias Authx.Oauth.Resources.Client

  @impl true
  def validate(changeset, _opts, _context) do
    with name when not is_nil(name) <- Ash.Changeset.get_attribute(changeset, :client_name),
         developer_id when not is_nil(developer_id) <-
           Ash.Changeset.get_attribute(changeset, :developer_id) do
      Client
      |> Ash.Query.filter(developer_id == ^developer_id and client_name == ^name)
      |> exclude_self(changeset)
      |> Ash.read_one(authorize?: false)
      |> case do
        {:ok, nil} ->
          :ok

        {:ok, _client} ->
          {:error, field: :client_name, message: "already has a client with this name"}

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

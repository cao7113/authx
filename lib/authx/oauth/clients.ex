defmodule Authx.Oauth.Clients do
  @moduledoc """
  Client registration and lookup operations for the OAuth domain.

  Every function takes an `Authx.Accounts.User` as the acting actor;
  ownership and visibility are enforced by the client policies.
  """

  require Ash.Query

  alias Authx.Accounts.User
  alias Authx.Audit
  alias Authx.Developers.Developer
  alias Authx.Oauth.Resources.Client

  @list_attributes [:redirect_uris, :grant_types, :response_types]

  @doc """
  Returns the default registration attributes for a public OIDC client.

  Both the developer console and operational entry points use this function so
  the defaults cannot drift. `redirect_uris` may be a single URI or a list.
  """
  def default_attrs(client_name, redirect_uris) do
    %{
      client_name: client_name,
      redirect_uris: List.wrap(redirect_uris),
      grant_types: ["authorization_code"],
      response_types: ["code"],
      token_endpoint_auth_method: "none",
      scope: "openid email"
    }
  end

  def register(developer_user, attrs, opts \\ []) do
    opts = Keyword.put(opts, :actor, developer_user)

    Client
    |> Ash.transact(fn ->
      Client
      |> Ash.Changeset.for_create(:register, attrs, opts)
      |> Ash.create(opts)
      |> case do
        {:ok, client} -> audit(client, "client.registered", developer_user)
        error -> error
      end
    end)
  end

  @doc """
  Updates a client owned by `developer`.

  Only the owning developer can update its clients; ownership itself is never
  accepted as input.
  """
  def update(developer, %Client{} = client, attrs) do
    Client
    |> Ash.transact(fn ->
      client
      |> Ash.Changeset.for_update(:update, attrs, actor: developer)
      |> Ash.update(actor: developer)
      |> case do
        {:ok, updated} -> audit(updated, "client.updated", developer)
        error -> error
      end
    end)
  end

  @doc """
  Disables a client owned by `developer`.

  New authorization and token requests for the client are rejected with
  `invalid_client`; already issued tokens stay valid until they expire.
  """
  def disable(developer, %Client{} = client) do
    set_disabled(developer, client, :disable, "client.disabled")
  end

  @doc """
  Re-enables a disabled client owned by `developer`.
  """
  def enable(developer, %Client{} = client) do
    set_disabled(developer, client, :enable, "client.enabled")
  end

  defp set_disabled(developer, %Client{} = client, action, event) do
    Client
    |> Ash.transact(fn ->
      client
      |> Ash.Changeset.for_update(action, %{}, actor: developer)
      |> Ash.update(actor: developer)
      |> case do
        {:ok, updated} -> audit(updated, event, developer)
        error -> error
      end
    end)
  end

  @doc """
  Fetches one of `developer`'s clients by name.

  Returns `{:ok, client}`, `{:error, :not_found}` when it does not exist, or
  `{:error, error}`. Only the acting developer's clients are visible.
  """
  def fetch_by_name(developer_user, client_name) when is_binary(client_name) do
    Client
    |> Ash.Query.filter(
      client_name == ^client_name and developer_id == ^developer_id(developer_user)
    )
    |> Ash.Query.limit(1)
    |> Ash.read_one(actor: developer_user)
    |> to_fetch_result()
  end

  @doc """
  Fetches one of `developer`'s clients by id.

  Returns `{:ok, client}`, `{:error, :not_found}` when it does not exist, or
  `{:error, error}`.
  """
  def fetch_by_id(developer_user, client_id) when is_binary(client_id) do
    case Ecto.UUID.cast(client_id) do
      {:ok, uuid} ->
        Client
        |> Ash.Query.filter(id == ^uuid and developer_id == ^developer_id(developer_user))
        |> Ash.read_one(actor: developer_user)
        |> to_fetch_result()

      :error ->
        {:error, :not_found}
    end
  end

  @doc """
  Returns all clients owned by `developer`, sorted by name.

  Always returns a list; read failures are raised.
  """
  def list(developer_user) do
    Client
    |> Ash.Query.filter(developer_id == ^developer_id(developer_user))
    |> Ash.Query.sort(client_name: :asc)
    |> Ash.read!(actor: developer_user)
  end

  def ensure(developer_user, client_name, redirect_uris, opts \\ []) do
    {scope, opts} = Keyword.pop(opts, :scope)
    attrs = default_attrs(client_name, redirect_uris) |> put_scope(scope)

    case fetch_by_name(developer_user, client_name) do
      {:error, :not_found} -> register(developer_user, attrs, opts)
      {:ok, client} -> verify(client, attrs, developer_user)
      {:error, error} -> {:error, error}
    end
  end

  defp put_scope(attrs, nil), do: attrs
  defp put_scope(attrs, scope) when is_binary(scope), do: %{attrs | scope: scope}

  defp verify(client, attrs, developer) do
    expected = Map.put(attrs, :developer_id, developer_id(developer))
    actual = Map.take(client, Map.keys(expected))

    if equivalent?(actual, expected) do
      {:ok, client}
    else
      {:error, {:client_mismatch, %{client_id: client.id, expected: expected, actual: actual}}}
    end
  end

  defp equivalent?(actual, expected) do
    Enum.all?(expected, fn {key, value} ->
      if key in @list_attributes do
        sort_list(Map.get(actual, key)) == sort_list(value)
      else
        Map.get(actual, key) == value
      end
    end)
  end

  defp to_fetch_result({:ok, nil}), do: {:error, :not_found}
  defp to_fetch_result(result), do: result

  defp audit(client, event, actor) do
    attrs = %{
      event: event,
      actor_user_id: actor_user_id(actor),
      subject_user_id: actor_user_id(actor),
      target_type: "oauth_client",
      target_id: client.id,
      metadata: %{"client_name" => client.client_name}
    }

    case Audit.record(attrs) do
      {:ok, _event} -> client
      {:error, error} -> {:error, error}
    end
  end

  defp actor_user_id(%User{id: id}), do: id
  defp actor_user_id(%Developer{user_id: id}), do: id
  defp actor_user_id(_), do: nil

  defp developer_id(%Developer{id: developer_id}), do: developer_id

  defp developer_id(%{id: user_id}) do
    case Developer
         |> Ash.Query.filter(user_id == ^user_id)
         |> Ash.read_one(authorize?: false) do
      {:ok, %{id: developer_id}} -> developer_id
      _ -> nil
    end
  end

  defp sort_list(value) when is_list(value), do: Enum.sort(value)
  defp sort_list(value), do: value
end

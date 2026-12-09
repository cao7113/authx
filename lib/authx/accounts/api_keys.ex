defmodule Authx.Accounts.ApiKeys do
  @moduledoc """
  User-facing API key operations.

  Keys belong to `Authx.Accounts.User` records. Creating or deleting a key
  requires a browser session; an API key cannot manage other API keys.
  """

  require Ash.Query

  alias Authx.Accounts.ApiKey
  alias Authx.Accounts.User
  alias Authx.Audit

  @touch_interval_seconds 60

  @doc "Lists the user's API keys, newest first."
  def list_api_keys(%User{id: user_id} = user) do
    ApiKey
    |> Ash.Query.filter(user_id == ^user_id)
    |> Ash.Query.sort(inserted_at: :desc)
    |> Ash.read!(actor: user)
  end

  @doc """
  Fetches one of the user's API keys by id.

  Returns `{:ok, api_key}`, `{:error, :not_found}`, or `{:error, error}`.
  """
  def fetch_api_key(%User{id: user_id} = user, api_key_id) when is_binary(api_key_id) do
    case Ecto.UUID.cast(api_key_id) do
      {:ok, uuid} ->
        ApiKey
        |> Ash.Query.filter(id == ^uuid and user_id == ^user_id)
        |> Ash.read_one(actor: user)
        |> to_fetch_result()

      :error ->
        {:error, :not_found}
    end
  end

  def get_api_key_by_name(%User{id: user_id} = user, name) when is_binary(name) do
    ApiKey
    |> Ash.Query.filter(user_id == ^user_id and name == ^name)
    |> Ash.read_one(actor: user)
    |> to_fetch_result()
  end

  def ensure_api_key(%User{} = user, name, opts \\ []) do
    found =
      case get_api_key_by_name(user, name) do
        {:ok, api_key} ->
          if Keyword.get(opts, :force, false) do
            delete_api_key(user, api_key)
            nil
          else
            api_key
          end

        _ ->
          nil
      end

    if found do
      {:ok, found}
    else
      days = Keyword.get(opts, :days, 90)

      with {:ok, {api_key, plaintext}} <- create_api_key(user, name, days) do
        {:ok, Map.put(api_key, :plaintext_key, plaintext)}
      end
    end
  end

  @doc """
  Creates an API key for `user`.

  Returns `{:ok, {api_key, plaintext}}`. `plaintext` is only available at this
  moment; it is never stored and must not be logged.
  """
  def create_api_key(%User{} = user, attrs) when is_map(attrs) do
    ApiKey
    |> Ash.transact(fn ->
      ApiKey
      |> Ash.Changeset.for_create(:create, attrs, actor: user)
      |> Ash.create(actor: user)
      |> case do
        {:ok, api_key} -> audit_created(api_key, user)
        error -> error
      end
    end)
  end

  def create_api_key(%User{} = user, name, days \\ 90) do
    expires_at = DateTime.add(DateTime.utc_now(), days, :day)
    create_api_key(user, %{name: name, expires_at: expires_at})
  end

  @doc """
  Permanently deletes one of the user's keys.

  The key stops authenticating immediately and its name is freed for reuse.
  Records an `api_key.deleted` audit event in the same transaction.
  """
  def delete_api_key(%User{} = user, %ApiKey{} = api_key) do
    ApiKey
    |> Ash.transact(fn ->
      with {:ok, _deleted} <-
             Ash.destroy(api_key, action: :delete, actor: user, return_destroyed?: true),
           {:ok, _event} <- audit_deleted(api_key, user) do
        # `Ash.transact/2` wraps a non-error return in `{:ok, ...}`.
        api_key
      end
    end)
  end

  @doc """
  Updates `last_used_at` after a successful authentication.

  The write is throttled to at most once per minute per key. This is internal
  bookkeeping, so it ignores policies.
  """
  def touch_api_key(%ApiKey{} = api_key) do
    if touch_due?(api_key.last_used_at) do
      api_key
      |> Ash.Changeset.for_update(:touch, %{})
      |> Ash.update(authorize?: false)
    else
      {:ok, api_key}
    end
  end

  defp touch_due?(nil), do: true

  defp touch_due?(%DateTime{} = last_used_at) do
    DateTime.diff(DateTime.utc_now(), last_used_at, :second) >= @touch_interval_seconds
  end

  defp audit_created(api_key, user) do
    attrs = %{
      event: "api_key.created",
      actor_user_id: user.id,
      subject_user_id: user.id,
      target_type: "api_key",
      target_id: api_key.id,
      metadata: %{
        "name" => api_key.name,
        "expires_at" => DateTime.to_iso8601(api_key.expires_at)
      }
    }

    with {:ok, _event} <- Audit.record(attrs) do
      {api_key, api_key.__metadata__.plaintext_api_key}
    end
  end

  defp audit_deleted(api_key, user) do
    attrs = %{
      event: "api_key.deleted",
      actor_user_id: user.id,
      subject_user_id: user.id,
      target_type: "api_key",
      target_id: api_key.id,
      metadata: %{"name" => api_key.name}
    }

    Audit.record(attrs)
  end

  defp to_fetch_result({:ok, nil}), do: {:error, :not_found}
  defp to_fetch_result(result), do: result
end

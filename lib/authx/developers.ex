defmodule Authx.Developers do
  require Ash.Query

  alias Authx.Accounts
  alias Authx.Accounts.User
  alias Authx.Developers.Developer
  alias Authx.Developers.Domain

  def list(_filters \\ %{}),
    do: Ash.read(Developer, domain: Domain, authorize?: false)

  def ensure_developer(%User{} = user, %User{} = admin_user) do
    if developer = get_developer_by_user_ref(user) do
      if developer.status == :active do
        {:ok, developer}
      else
        grant_developer_to(user, admin_user)
      end
    else
      grant_developer_to(user, admin_user)
    end
  end

  def grant_developer_to(%User{id: user_id} = _user, %User{} = actor, opts \\ []) do
    opts_with_actor = Keyword.put(opts, :actor, actor)

    Developer
    |> Ash.Changeset.for_create(:grant, %{user_id: user_id}, opts_with_actor)
    |> Ash.create(Keyword.put_new(opts_with_actor, :domain, Domain))
  end

  def get_developer_by_user_ref(user_ref, opts \\ []) do
    with {:ok, %User{id: user_id} = user} <- Accounts.fetch_user_by_ref(user_ref) do
      opts = Keyword.put_new(opts, :actor, user)

      Developer
      |> Ash.Query.filter(user_id == ^user_id)
      |> Ash.read_one(Keyword.merge([domain: Domain], opts))
      |> case do
        {:ok, developer} -> developer
        _ -> nil
      end
    else
      _ -> nil
    end
  end

  def get_developer_by_id(developer_id, opts \\ [])
      when is_binary(developer_id) do
    Developer
    |> Ash.Query.filter(id == ^developer_id)
    |> Ash.read_one(Keyword.merge([authorize?: false], opts))
    |> case do
      {:ok, developer} -> developer
      _ -> nil
    end
  end

  def active_developer_user?(user_ref) do
    if developer = get_developer_by_user_ref(user_ref) do
      developer.status == :active
    else
      false
    end
  end
end

defmodule Authx.Admins do
  require Ash.Query
  require Logger

  alias Authx.Accounts
  alias Authx.Accounts.User
  alias Authx.Admins.Admin
  alias Authx.Admins.Domain

  def list(_filters \\ %{}) do
    Ash.read(Admin, domain: Domain, authorize?: false)
  end

  def fetch_admin_by_user_ref(user_ref, opts \\ []) do
    with {:ok, %User{id: user_id} = user} <- Accounts.fetch_user_by_ref(user_ref) do
      # 注意：这里如不设置 authorize?: false，因为读取时会执行admin? check，可能导致死循环
      opts = Keyword.merge([domain: Domain, actor: user, authorize?: false], opts)

      Admin
      |> Ash.Query.filter(user_id == ^user_id)
      |> Ash.read_one(opts)
      |> case do
        {:ok, admin} ->
          {:ok, admin}

        _ ->
          {:error, :not_admin}
      end
    else
      _ -> {:error, :not_found_user}
    end
  end

  def get_admin_by_user_ref(user_ref, opts \\ []) do
    with {:ok, admin} <- fetch_admin_by_user_ref(user_ref, opts) do
      admin
    else
      _ -> nil
    end
  end

  def master_email do
    Application.get_env(:authx, :master_email)
  end

  def master do
    get_admin_user(master_email())
  end

  def fetch_admin_user_by_ref(user_ref, opts \\ []) do
    case fetch_admin_by_user_ref(user_ref, opts) do
      {:ok, _admin} ->
        # or Ash.load(admin, :user) then got user
        Accounts.fetch_user_by_ref(user_ref)

      other ->
        other
    end
  end

  def get_admin_user(user_ref, opts \\ []) do
    case fetch_admin_user_by_ref(user_ref, opts) do
      {:ok, admin_user} -> admin_user
      _ -> nil
    end
  end

  def admin?(user_ref, opts \\ []) do
    admin = get_admin_by_user_ref(user_ref, opts)
    not is_nil(admin)
  end

  @doc "Grants admin access to `user`, performed by `actor`."
  def grant_admin(%User{} = user, %User{} = actor) do
    grant_record(user, actor, authorize?: true)
  end

  defp grant_record(%User{id: user_id, email: email} = user, actor, opts) do
    if admin?(user) do
      Logger.info("User #{email}(#{user_id}) is already an admin.")
      {:ok, user}
    else
      opts = Keyword.merge([domain: Domain, actor: actor], opts)

      Admin
      |> Ash.Changeset.for_create(:grant, %{user_id: user_id}, actor: actor)
      |> Ash.create(opts)
    end
  end

  @doc "Grants administrator access during a bootstrap flow without an actor."
  def bootstrap_admin(%User{} = user) do
    grant_record(user, nil, authorize?: false)
  end
end

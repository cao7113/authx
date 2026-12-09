defmodule Authx.Ops do
  @moduledoc """
  Upper-layer operational entry points for remote shells and mix tasks.

  Emails always identify an Authx **user**. A developer has no email of its
  own; use the email of the user that developer access was granted to.

  Domains operate on records, so this module resolves users and developers
  before calling `Authx.Developers` or `Authx.Oauth.Clients`. Mutations still
  run through Ash policies with the resolved user or developer as the actor;
  only the identity lookup bypasses read authorization.

  Never call this module from the web application.
  """

  alias Authx.Accounts
  alias Authx.Accounts.User
  alias Authx.Admins
  alias Authx.Accounts.ApiKeys.Fixed, as: FixedApiKey
  alias Authx.Developers
  alias Authx.Oauth.Clients

  def setup(user_ref) do
    admin_user = bootstrap_admin_user(user_ref)
    {:ok, developer} = bootstrap_developer(user_ref, admin_user)
    %{admin_user: admin_user, developer: developer}
  end

  def bootstrap_admin_user(email) when is_binary(email) do
    with {:ok, user} when not is_nil(user) <- Accounts.fetch_user_by_ref(email) do
      bootstrap_admin_user(user)
    else
      {:ok, nil} -> {:error, :user_not_found}
      error -> error
    end
  end

  def bootstrap_admin_user(%User{} = user) do
    with {:ok, _admin} <- Admins.bootstrap_admin(user),
         {:ok, user} <- manual_confirm(user, user) do
      {:ok, user}
    end
  end

  def ensure_new_admin_user(email, password) when is_binary(email) and is_binary(password) do
    case Accounts.fetch_user_by_ref(email) do
      {:ok, %User{} = user} ->
        bootstrap_admin_user(user)

      {:ok, nil} ->
        with {:ok, user} <- Accounts.register_user(email, password) do
          bootstrap_admin_user(user)
        end

      error ->
        error
    end
  end

  @doc "Confirms a user during an operational bootstrap flow."

  def bootstrap_developer(user_ref, admin_user_ref) do
    with {:ok, user} <- Accounts.fetch_user_by_ref(user_ref),
         {:ok, admin_user} <- Admins.fetch_admin_user_by_ref(admin_user_ref) do
      Developers.ensure_developer(user, admin_user)
    end
  end

  def ensure_fixed_api_key(user_ref) do
    with {:ok, user} <- Accounts.fetch_user_by_ref(user_ref) do
      FixedApiKey.ensure!(user)
    end
  end

  @doc """
  Ensures a client named `client_name` exists for the developer identified by
  `user_email`.

  `opts` accepts `:scope` to override the default scope. Ownership always comes
  from the resolved developer, never from the caller.

  redirect_uri like `https://demo.site/auth/user/authx/callback` full path
  """
  def ensure_client(user_ref, client_name, redirect_uris, opts \\ [])
      when is_binary(client_name) do
    with {:ok, developer_user} <- Accounts.fetch_user_by_ref(user_ref) do
      Clients.ensure(developer_user, client_name, redirect_uris, opts)
    end
  end

  def manual_confirm(
        %Authx.Accounts.User{} = user,
        %Authx.Accounts.User{} = admin_user,
        confirmed_at \\ DateTime.utc_now()
      ) do
    with {:ok, confirmed_at} <- cast_confirmed_at(confirmed_at) do
      user
      |> Ash.Changeset.for_update(:manual_confirm, %{confirmed_at: confirmed_at},
        actor: admin_user
      )
      |> Ash.update(actor: admin_user)
    end
  end

  defp cast_confirmed_at(%DateTime{} = confirmed_at), do: {:ok, confirmed_at}

  defp cast_confirmed_at(%NaiveDateTime{} = confirmed_at),
    do: DateTime.from_naive(confirmed_at, "Etc/UTC")

  defp cast_confirmed_at(confirmed_at) when is_binary(confirmed_at) do
    case DateTime.from_iso8601(confirmed_at) do
      {:ok, datetime, _offset} -> {:ok, datetime}
      _ -> {:error, :invalid_confirmed_at}
    end
  end

  defp cast_confirmed_at(_confirmed_at), do: {:error, :invalid_confirmed_at}
end

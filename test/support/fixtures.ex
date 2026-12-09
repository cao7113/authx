defmodule Authx.Fixtures do
  @moduledoc """
  Fixtures for users, developers and OAuth clients.
  """

  alias Authx.Accounts.User
  alias Authx.Admins.Admin
  alias Authx.Developers
  alias Authx.Oauth.Clients

  @developer_email "developer@example.com"
  @password "test_password"
  @hashed_password (
                     {:ok, hash} = AshAuthentication.BcryptProvider.hash(@password)
                     hash
                   )
  @redirect_uri "http://localhost:4001/auth/user/authx/callback"

  @client_attrs %{
    client_name: "Test client",
    redirect_uris: [@redirect_uri],
    grant_types: ["authorization_code"],
    response_types: ["code"],
    token_endpoint_auth_method: "none",
    scope: "openid email profile"
  }

  @doc "The client metadata used by `register/2`."
  def client_attrs, do: @client_attrs

  @doc "The redirect URI registered by test clients."
  def redirect_uri, do: @redirect_uri

  @doc "Creates a user and optionally grants administrator access."
  def create_user(email, role \\ :user) do
    user =
      Ash.Seed.seed!(User, %{
        email: email,
        hashed_password: @hashed_password,
        confirmed_at: DateTime.utc_now()
      })

    if role == :admin do
      {:ok, _admin} =
        Admin
        |> Ash.Changeset.for_create(:grant, %{user_id: user.id})
        |> Ash.create(domain: Authx.Admins, authorize?: false)
    end

    user
  end

  @doc """
  Creates an active developer: a user with the given email, granted developer
  access by its own administrator.

  Returns the `Authx.Developers.Developer` record, which is the actor
  developer-facing actions take.
  """
  def create_developer_user(email \\ @developer_email) do
    admin_user = create_user("admin-" <> email, :admin)
    user = create_user(email, :user)

    {:ok, developer_user} = Developers.grant_developer_to(user, admin_user)
    developer_user
  end

  @doc """
  Creates an active developer and returns `{user, developer}`.

  The user is the actor used by Web/API sessions; the developer record is the
  actor used by some existing domain tests.
  """
  def create_developer_account(email \\ @developer_email) do
    developer = create_developer_user(email)

    {:ok, user} = Authx.Accounts.fetch_user_by_ref(email)

    {user, developer}
  end

  @doc "Registers a client owned by `developer`, with test defaults."
  def register_client(developer, attrs \\ %{}) do
    {:ok, client} = Clients.register(developer, Map.merge(@client_attrs, attrs))
    client
  end

  @doc """
  Grants `user` consent for `client` at `scope`, using the protocol helper so
  tests exercise the same write path as the authorization endpoint.
  """
  def grant_consent(user, client, scope \\ "openid email") do
    AshAuthentication.Oauth2Server.Authorize.grant_consent!(
      Authx.Oauth.Oidc.Server,
      user,
      client,
      scope
    )
  end
end

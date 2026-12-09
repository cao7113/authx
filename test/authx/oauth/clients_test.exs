defmodule Authx.Oauth.ClientsTest do
  use Authx.DataCase, async: false

  import Authx.Fixtures

  alias AshAuthentication.Oauth2Server.Authorize
  alias Authx.Accounts
  alias Authx.Audit.Event
  alias Authx.Developers.Developer
  alias Authx.Oauth.Clients
  alias Authx.Oauth.Oidc.Server, as: OidcServer
  alias Authx.Oauth.Resources.Client

  describe "client ownership" do
    test "a developer registers a client and owns it" do
      developer = create_developer_user("owner@example.com")

      assert {:ok, client} = Clients.register(developer, client_attrs())
      assert client.developer_id == developer.id

      assert [found] = Clients.list(developer)
      assert found.id == client.id
    end

    test "the owner is taken from the actor, not from input" do
      owner = create_developer_user("owner-input@example.com")
      other = create_developer_user("other-input@example.com")

      assert {:error, %Ash.Error.Invalid{}} =
               Clients.register(owner, Map.put(client_attrs(), :developer_id, other.id))

      assert [] = Clients.list(other)
    end

    test "a client cannot be registered without an acting developer" do
      changeset = Ash.Changeset.for_create(Client, :register, client_attrs())

      refute changeset.valid?

      assert Enum.any?(changeset.errors, fn error ->
               Exception.message(error) =~ "an active developer must register the client"
             end)

      assert {:error, _error} = Ash.create(changeset)
    end

    test "the actor must be a developer that is still active" do
      # A developer struct that is not (or no longer) an active record cannot
      # be used to register clients.
      stale = %Developer{id: Ecto.UUID.generate(), status: :active}

      changeset = Ash.Changeset.for_create(Client, :register, client_attrs(), actor: stale)

      refute changeset.valid?
      assert {:error, _error} = Ash.create(changeset, actor: stale)
    end
  end

  describe "client provisioning" do
    test "default_attrs/2 builds complete public-client metadata" do
      attrs = Clients.default_attrs("Provisioned", redirect_uri())

      assert attrs == %{
               client_name: "Provisioned",
               redirect_uris: [redirect_uri()],
               grant_types: ["authorization_code"],
               response_types: ["code"],
               token_endpoint_auth_method: "none",
               scope: "openid email"
             }

      assert Clients.default_attrs("One URI", redirect_uri()).redirect_uris ==
               [redirect_uri()]
    end

    test "ensure/3 creates the client when absent and is repeatable" do
      developer = create_developer_user("provision@example.com")

      assert {:ok, client} = Clients.ensure(developer, "Provisioned", redirect_uri())
      assert client.developer_id == developer.id

      assert {:ok, again} = Clients.ensure(developer, "Provisioned", redirect_uri())
      assert again.id == client.id
      assert [_] = Clients.list(developer)
    end

    test "ensure/3 returns a conflict instead of overwriting settings" do
      developer = create_developer_user("conflict@example.com")

      assert {:ok, client} = Clients.ensure(developer, "Conflicting", redirect_uri())

      assert {:error, {:client_mismatch, %{client_id: client_id}}} =
               Clients.ensure(developer, "Conflicting", ["http://localhost:4001/other/callback"])

      assert client_id == client.id

      assert {:ok, reloaded} = Clients.fetch_by_name(developer, "Conflicting")
      assert reloaded.redirect_uris == [redirect_uri()]
    end

    test "fetch_by_name/2 scopes the lookup to the acting developer" do
      owner = create_developer_user("fetch-owner@example.com")
      other = create_developer_user("fetch-other@example.com")
      _client = register_client(owner, %{client_name: "Owned"})

      assert {:ok, %Client{}} = Clients.fetch_by_name(owner, "Owned")
      assert {:error, :not_found} = Clients.fetch_by_name(other, "Owned")
    end

    test "list/1 sorts by name" do
      developer = create_developer_user("sorted@example.com")
      register_client(developer, %{client_name: "Zeta"})
      register_client(developer, %{client_name: "Alpha"})

      assert [%{client_name: "Alpha"}, %{client_name: "Zeta"}] =
               Clients.list(developer)
    end
  end

  describe "client updates" do
    test "the owner updates the client" do
      developer = create_developer_user("update-owner@example.com")
      client = register_client(developer, %{client_name: "Updatable"})
      new_uris = ["https://app.example.com/auth/user/authx/callback"]

      assert {:ok, updated} =
               Clients.update(developer, client, %{
                 client_name: "Updated",
                 redirect_uris: new_uris
               })

      assert updated.client_name == "Updated"
      assert updated.redirect_uris == new_uris
    end

    test "another developer cannot update the client" do
      owner = create_developer_user("update-a@example.com")
      other = create_developer_user("update-b@example.com")
      client = register_client(owner, %{client_name: "Private"})

      assert {:error, %Ash.Error.Forbidden{}} =
               Clients.update(other, client, %{
                 redirect_uris: ["https://evil.example.com/callback"]
               })
    end

    test "a user actor with active developer access updates their own client" do
      email = "update-user-actor@example.com"
      developer = create_developer_user(email)
      client = register_client(developer, %{client_name: "User actor"})

      {:ok, user} = Accounts.fetch_user_by_ref(email)

      assert {:ok, updated} =
               Clients.update(user, client, %{
                 client_name: "Updated by user actor",
                 redirect_uris: ["https://app.example.com/auth/user/authx/callback"]
               })

      assert updated.client_name == "Updated by user actor"
    end

    test "another developer's user actor cannot update the client" do
      owner = create_developer_user("update-user-a@example.com")
      other_email = "update-user-b@example.com"
      _other = create_developer_user(other_email)
      client = register_client(owner, %{client_name: "Private user actor"})

      {:ok, other_user} = Accounts.fetch_user_by_ref(other_email)

      assert {:error, %Ash.Error.Forbidden{}} =
               Clients.update(other_user, client, %{
                 redirect_uris: ["https://evil.example.com/callback"]
               })
    end

    test "a plain user actor cannot update the client" do
      developer = create_developer_user("update-plain-owner@example.com")
      client = register_client(developer, %{client_name: "Not for plain users"})
      plain_user = create_user("update-plain-user@example.com", :user)

      assert {:error, %Ash.Error.Forbidden{}} =
               Clients.update(plain_user, client, %{
                 redirect_uris: ["https://evil.example.com/callback"]
               })
    end

    test "invalid redirect URIs are rejected" do
      developer = create_developer_user("update-invalid@example.com")
      client = register_client(developer, %{client_name: "Validated"})

      assert {:error, %Ash.Error.Invalid{}} =
               Clients.update(developer, client, %{
                 redirect_uris: ["http://insecure.example.com/callback"]
               })
    end

    test "ownership cannot be changed through input" do
      owner = create_developer_user("update-keep@example.com")
      other = create_developer_user("update-steal@example.com")
      client = register_client(owner, %{client_name: "Owned"})

      assert {:error, %Ash.Error.Invalid{}} =
               Clients.update(owner, client, %{developer_id: other.id})
    end
  end

  describe "client audits" do
    test "registering and updating record audit events" do
      developer = create_developer_user("audit-client@example.com")

      assert {:ok, client} = Clients.register(developer, client_attrs())
      assert {:ok, _updated} = Clients.update(developer, client, %{client_name: "Renamed"})

      events =
        Event
        |> Ash.read!(authorize?: false)
        |> Enum.filter(&(&1.target_id == client.id))

      assert Enum.sort(Enum.map(events, & &1.event)) ==
               ["client.registered", "client.updated"]

      assert Enum.all?(events, &(&1.actor_user_id == developer.user_id))
      assert Enum.all?(events, &(&1.metadata["client_name"] in ["Test client", "Renamed"]))
    end
  end

  describe "client lifecycle" do
    test "the owner disables and re-enables a client" do
      developer = create_developer_user("lifecycle@example.com")
      client = register_client(developer, %{client_name: "Lifecycle"})

      assert {:ok, disabled} = Clients.disable(developer, client)
      assert %DateTime{} = disabled.disabled_at

      assert {:ok, enabled} = Clients.enable(developer, disabled)
      assert is_nil(enabled.disabled_at)
    end

    test "another developer cannot disable the client" do
      owner = create_developer_user("disable-owner@example.com")
      other = create_developer_user("disable-other@example.com")
      client = register_client(owner, %{client_name: "Not yours"})

      assert {:error, %Ash.Error.Forbidden{}} = Clients.disable(other, client)
      assert {:ok, reloaded} = Clients.fetch_by_id(owner, client.id)
      assert is_nil(reloaded.disabled_at)
    end

    test "disabling and enabling are audited" do
      developer = create_developer_user("lifecycle-audit@example.com")
      client = register_client(developer, %{client_name: "Audited"})

      assert {:ok, disabled} = Clients.disable(developer, client)
      assert {:ok, _enabled} = Clients.enable(developer, disabled)

      events =
        Event
        |> Ash.read!(authorize?: false)
        |> Enum.filter(&(&1.target_id == client.id))
        |> Enum.map(& &1.event)

      assert "client.disabled" in events
      assert "client.enabled" in events
    end

    test "protocol reads hide disabled clients while console reads keep them" do
      developer = create_developer_user("lifecycle-protocol@example.com")
      client = register_client(developer, %{client_name: "Visible"})

      protocol_opts = [context: %{private: %{ash_authentication?: true}}]

      assert {:ok, %Client{}} = Ash.get(Client, client.id, protocol_opts)

      assert {:ok, disabled} = Clients.disable(developer, client)

      # `Ash.get/3` raises not-found by default; the protocol treats any
      # non-ok result as an unknown client.
      assert {:error, %Ash.Error.Invalid{}} = Ash.get(Client, client.id, protocol_opts)
      assert {:ok, %Client{id: id}} = Clients.fetch_by_id(developer, client.id)
      assert id == client.id
      assert %DateTime{} = disabled.disabled_at

      assert {:ok, _enabled} = Clients.enable(developer, disabled)
      assert {:ok, %Client{}} = Ash.get(Client, client.id, protocol_opts)
    end

    test "the authorize request rejects a disabled client as invalid_client" do
      developer = create_developer_user("lifecycle-authorize@example.com")
      client = register_client(developer, %{client_name: "Rejected"})

      params = %{
        "client_id" => client.id,
        "redirect_uri" => redirect_uri(),
        "response_type" => "code",
        "scope" => "openid email",
        "state" => "state",
        "nonce" => "nonce",
        "code_challenge" => Base.url_encode64(:crypto.hash(:sha256, "verifier"), padding: false),
        "code_challenge_method" => "S256"
      }

      assert {:ok, _validated} = Authorize.validate_request(OidcServer, params)

      assert {:ok, _disabled} = Clients.disable(developer, client)

      assert {:error, :bad_client, "invalid_client", _description} =
               Authorize.validate_request(OidcServer, params)

      assert {:ok, reloaded} = Clients.fetch_by_id(developer, client.id)
      {:ok, _enabled} = Clients.enable(developer, reloaded)
      assert {:ok, _validated} = Authorize.validate_request(OidcServer, params)
    end
  end

  describe "supported configuration" do
    test "registers the supported grant, response and scope values" do
      developer = create_developer_user("config-ok@example.com")

      assert {:ok, client} =
               Clients.register(developer, %{
                 client_attrs()
                 | grant_types: ["authorization_code"],
                   response_types: ["code"],
                   scope: "openid email profile mcp"
               })

      assert client.scope == "openid email profile mcp"
    end

    test "rejects an unsupported grant type" do
      developer = create_developer_user("config-grant@example.com")

      assert {:error, %Ash.Error.Invalid{} = error} =
               Clients.register(developer, %{client_attrs() | grant_types: ["client_credentials"]})

      assert field_error?(error, :grant_types)
      assert [] = Clients.list(developer)
    end

    test "rejects an unsupported response type" do
      developer = create_developer_user("config-response@example.com")

      assert {:error, %Ash.Error.Invalid{} = error} =
               Clients.register(developer, %{client_attrs() | response_types: ["token"]})

      assert field_error?(error, :response_types)
    end

    test "rejects an unsupported scope on register and update" do
      developer = create_developer_user("config-scope@example.com")

      assert {:error, %Ash.Error.Invalid{} = error} =
               Clients.register(developer, %{client_attrs() | scope: "openid admin"})

      assert field_error?(error, :scope)
      assert [] = Clients.list(developer)

      client = register_client(developer, %{client_name: "Scope update"})

      assert {:error, %Ash.Error.Invalid{} = error} =
               Clients.update(developer, client, %{scope: "openid offline_access"})

      assert field_error?(error, :scope)

      assert {:ok, reloaded} = Clients.fetch_by_id(developer, client.id)
      assert reloaded.scope == "openid email profile"
    end
  end

  describe "client name uniqueness" do
    test "the same developer cannot register two clients with the same name" do
      developer = create_developer_user("unique-name@example.com")
      _client = register_client(developer, %{client_name: "Same name"})

      assert {:error, %Ash.Error.Invalid{} = error} =
               Clients.register(developer, %{client_attrs() | client_name: "Same name"})

      assert field_error?(error, :client_name)
      assert [_] = Clients.list(developer)
    end

    test "different developers may use the same client name" do
      first = create_developer_user("unique-first@example.com")
      second = create_developer_user("unique-second@example.com")

      assert {:ok, _} = Clients.register(first, %{client_attrs() | client_name: "Shared"})
      assert {:ok, _} = Clients.register(second, %{client_attrs() | client_name: "Shared"})
    end
  end

  defp field_error?(%Ash.Error.Invalid{errors: errors}, field) do
    Enum.any?(errors, &match?(%{field: ^field}, &1))
  end

  describe "client visibility" do
    test "the developer console only lists the acting developer's clients" do
      owner = create_developer_user("owner-scope@example.com")
      other = create_developer_user("other-scope@example.com")
      client = register_client(owner)

      assert [found] = Clients.list(owner)
      assert found.id == client.id

      assert [] = Clients.list(other)
    end

    test "an authenticated user can read client metadata" do
      owner = create_developer_user("owner-plain@example.com")
      client = register_client(owner)
      user = create_user("plain-reader@example.com", :user)

      assert {:ok, [found]} = Ash.read(Client, actor: user)
      assert found.id == client.id
    end

    test "anonymous actors cannot read clients" do
      owner = create_developer_user("owner-anon@example.com")
      _client = register_client(owner)

      assert {:ok, []} = Ash.read(Client)
    end
  end
end

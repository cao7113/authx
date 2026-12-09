defmodule AuthxWeb.Api.ClientsApiTest do
  use AuthxWeb.ConnCase, async: false

  import Authx.Fixtures

  alias Authx.Accounts.ApiKey
  alias Authx.Accounts.ApiKeys
  alias Authx.Oauth.Clients

  @json_api "application/vnd.api+json"

  setup do
    {user, developer} = create_developer_account("api-clients@example.com")
    client = register_client(developer, %{client_name: "API App"})

    {:ok, {api_key, plaintext}} =
      ApiKeys.create_api_key(user, %{
        name: "Test key",
        expires_at: DateTime.add(DateTime.utc_now(), 90, :day)
      })

    %{user: user, developer: developer, client: client, api_key: api_key, plaintext: plaintext}
  end

  defp authorized_conn(plaintext) do
    build_conn()
    |> put_req_header("authorization", "Bearer #{plaintext}")
    |> put_req_header("accept", @json_api)
  end

  defp json_body(conn), do: Jason.decode!(conn.resp_body)

  describe "authentication" do
    test "a missing key returns 401" do
      conn = build_conn() |> get("/api/v1/clients")
      assert conn.status == 401
    end

    test "an invalid key returns 401" do
      conn =
        build_conn()
        |> put_req_header("authorization", "Bearer authx_invalid_key")
        |> get("/api/v1/clients")

      assert conn.status == 401
    end

    test "a deleted key returns 401", %{user: user, api_key: api_key, plaintext: plaintext} do
      assert {:ok, _deleted} = ApiKeys.delete_api_key(user, api_key)

      conn = authorized_conn(plaintext) |> get("/api/v1/clients")
      assert conn.status == 401
    end

    test "a key owned by a non-developer cannot read clients" do
      plain_user = create_user("api-clients-plain@example.com", :user)

      changeset =
        Ash.Changeset.for_create(
          ApiKey,
          :create,
          %{
            name: "Plain key",
            expires_at: DateTime.add(DateTime.utc_now(), 90, :day)
          },
          actor: plain_user
        )

      assert {:ok, key} = Ash.create(changeset, authorize?: false)
      plaintext = key.__metadata__.plaintext_api_key

      conn = authorized_conn(plaintext) |> get("/api/v1/clients")
      assert conn.status == 403
    end
  end

  describe "reading clients" do
    test "lists only the key owner's clients", %{plaintext: plaintext, client: client} do
      {_other_user, other_developer} = create_developer_account("api-clients-other@example.com")
      other_client = register_client(other_developer, %{client_name: "Other App"})

      conn = authorized_conn(plaintext) |> get("/api/v1/clients")
      assert conn.status == 200

      body = json_body(conn)
      ids = Enum.map(body["data"], & &1["id"])

      assert client.id in ids
      refute other_client.id in ids
    end

    test "returns only whitelisted attributes", %{plaintext: plaintext, client: client} do
      conn = authorized_conn(plaintext) |> get("/api/v1/clients/#{client.id}")
      assert conn.status == 200

      attributes = json_body(conn)["data"]["attributes"]
      assert attributes["client_name"] == "API App"
      refute Map.has_key?(attributes, "developer_id")
      refute Map.has_key?(attributes, "api_key_hash")
    end

    test "another developer's client is not visible", %{plaintext: plaintext} do
      {_other_user, other_developer} = create_developer_account("api-clients-hidden@example.com")
      other_client = register_client(other_developer, %{client_name: "Hidden App"})

      conn = authorized_conn(plaintext) |> get("/api/v1/clients/#{other_client.id}")
      assert conn.status in [403, 404]
    end
  end

  describe "writing clients" do
    test "creates a client owned by the key owner", %{
      user: user,
      developer: developer,
      plaintext: plaintext
    } do
      body = %{
        data: %{
          type: "client",
          attributes: %{
            client_name: "Created via API",
            redirect_uris: ["https://api.example.com/callback"]
          }
        }
      }

      conn =
        authorized_conn(plaintext)
        |> put_req_header("content-type", @json_api)
        |> post("/api/v1/clients", Jason.encode!(body))

      assert conn.status in [200, 201]

      assert {:ok, created} = Clients.fetch_by_name(user, "Created via API")
      assert created.developer_id == developer.id
      assert created.redirect_uris == ["https://api.example.com/callback"]
    end

    test "updates the owner's client", %{user: user, client: client, plaintext: plaintext} do
      body = %{
        data: %{
          type: "client",
          attributes: %{client_name: "Renamed via API"}
        }
      }

      conn =
        authorized_conn(plaintext)
        |> put_req_header("content-type", @json_api)
        |> patch("/api/v1/clients/#{client.id}", Jason.encode!(body))

      assert conn.status == 200
      assert {:ok, reloaded} = Clients.fetch_by_id(user, client.id)
      assert reloaded.client_name == "Renamed via API"
    end
  end

  describe "client lifecycle" do
    test "disables and re-enables a client", %{
      user: user,
      client: client,
      plaintext: plaintext
    } do
      body = %{data: %{type: "client", id: client.id}}

      conn =
        authorized_conn(plaintext)
        |> put_req_header("content-type", @json_api)
        |> patch("/api/v1/clients/#{client.id}/disable", Jason.encode!(body))

      assert conn.status == 200
      assert disabled_at = json_body(conn)["data"]["attributes"]["disabled_at"]
      assert {:ok, %DateTime{}, _offset} = DateTime.from_iso8601(disabled_at)
      assert %DateTime{} = elem(Clients.fetch_by_id(user, client.id), 1).disabled_at

      conn =
        authorized_conn(plaintext)
        |> put_req_header("content-type", @json_api)
        |> patch("/api/v1/clients/#{client.id}/enable", Jason.encode!(body))

      assert conn.status == 200
      assert is_nil(json_body(conn)["data"]["attributes"]["disabled_at"])
      assert is_nil(elem(Clients.fetch_by_id(user, client.id), 1).disabled_at)
    end

    test "another developer's client cannot be disabled", %{
      plaintext: plaintext
    } do
      {_other_user, other_developer} =
        create_developer_account("api-clients-lifecycle-other@example.com")

      other_client = register_client(other_developer, %{client_name: "Not mine"})
      body = %{data: %{type: "client", id: other_client.id}}

      conn =
        authorized_conn(plaintext)
        |> put_req_header("content-type", @json_api)
        |> patch("/api/v1/clients/#{other_client.id}/disable", Jason.encode!(body))

      assert conn.status in [403, 404]
    end
  end

  describe "validation errors" do
    test "rejects an unsupported scope with a 422 field error", %{plaintext: plaintext} do
      body = %{
        data: %{
          type: "client",
          attributes: %{
            client_name: "Bad scope",
            redirect_uris: ["https://api.example.com/callback"],
            scope: "openid admin"
          }
        }
      }

      conn =
        authorized_conn(plaintext)
        |> put_req_header("content-type", @json_api)
        |> post("/api/v1/clients", Jason.encode!(body))

      assert conn.status == 422
      assert [error] = json_body(conn)["errors"]
      assert error["source"]["pointer"] =~ "scope"
      assert error["detail"] =~ "unsupported value(s) admin"
    end

    test "rejects a duplicate client name with a 422 field error", %{
      plaintext: plaintext,
      client: client
    } do
      body = %{
        data: %{
          type: "client",
          attributes: %{
            client_name: client.client_name,
            redirect_uris: ["https://api.example.com/callback"]
          }
        }
      }

      conn =
        authorized_conn(plaintext)
        |> put_req_header("content-type", @json_api)
        |> post("/api/v1/clients", Jason.encode!(body))

      assert conn.status == 422
      assert [error] = json_body(conn)["errors"]
      assert error["source"]["pointer"] =~ "client_name"
      assert error["detail"] =~ "already has a client with this name"
    end
  end

  describe "open api" do
    test "the OpenAPI document is public" do
      conn = build_conn() |> get("/api/v1/open_api")
      assert conn.status == 200

      body = json_body(conn)
      assert String.starts_with?(body["openapi"], "3.")
    end
  end
end

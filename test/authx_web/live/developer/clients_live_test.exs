defmodule AuthxWeb.Developer.ClientsLiveTest do
  use AuthxWeb.ConnCase, async: false

  import Authx.Fixtures
  import Phoenix.LiveViewTest

  alias Authx.Oauth.Clients

  defp signed_in_conn(user), do: build_conn() |> sign_in_user(user)

  describe "access control" do
    test "redirects anonymous users to sign-in" do
      assert {:error, {:redirect, %{to: "/sign-in"}}} =
               live(build_conn(), ~p"/developer/clients")
    end

    test "redirects plain users away from the console" do
      user = create_user("console-plain@example.com", :user)

      assert {:error, {:redirect, %{to: "/"}}} =
               live(signed_in_conn(user), ~p"/developer/clients")
    end

    test "allows an active developer" do
      {user, _developer} = create_developer_account("console-dev@example.com")

      assert {:ok, _view, _html} = live(signed_in_conn(user), ~p"/developer/clients")
    end
  end

  describe "client list" do
    test "shows only the signed-in developer's clients" do
      {user, developer} = create_developer_account("console-list@example.com")
      client = register_client(developer, %{client_name: "Mine"})

      {_other_user, other_developer} =
        create_developer_account("console-other@example.com")

      other_client = register_client(other_developer, %{client_name: "Theirs"})

      {:ok, view, _html} = live(signed_in_conn(user), ~p"/developer/clients")

      assert has_element?(view, "#clients-#{client.id}", "Mine")
      refute has_element?(view, "#clients-#{other_client.id}")
    end

    test "marks disabled clients in the list" do
      {user, developer} = create_developer_account("console-list-disabled@example.com")
      client = register_client(developer, %{client_name: "Disabled"})

      assert {:ok, _disabled} = Clients.disable(developer, client)

      {:ok, view, _html} = live(signed_in_conn(user), ~p"/developer/clients")

      assert has_element?(view, "#clients-#{client.id}", "已停用")
    end
  end

  describe "creating a client" do
    test "creates a client owned by the developer and redirects to its detail" do
      {user, _developer} = create_developer_account("console-create@example.com")

      {:ok, view, _html} = live(signed_in_conn(user), ~p"/developer/clients/new")

      view
      |> form("#client-form",
        client: %{
          client_name: "New App",
          redirect_uris: "https://app.example.com/auth/callback",
          scope_email: "true",
          scope_profile: "false",
          scope_mcp: "false"
        }
      )
      |> render_submit()

      {:ok, client} = Clients.fetch_by_name(user, "New App")

      assert_redirect(view, ~p"/developer/clients/#{client.id}")
      assert client.redirect_uris == ["https://app.example.com/auth/callback"]
      assert client.scope == "openid email"
      assert client.token_endpoint_auth_method == "none"
    end

    test "rejects an insecure redirect URI with a field error" do
      {user, _developer} = create_developer_account("console-invalid@example.com")

      {:ok, view, _html} = live(signed_in_conn(user), ~p"/developer/clients/new")

      html =
        view
        |> form("#client-form",
          client: %{
            client_name: "Bad App",
            redirect_uris: "http://insecure.example.com/callback"
          }
        )
        |> render_submit()

      assert html =~ "redirect URIs must be https"
      assert has_element?(view, "#client-form")
      assert [] == Clients.list(user)
    end

    test "registers with the selected scopes" do
      {user, _developer} = create_developer_account("console-create-scope@example.com")

      {:ok, view, _html} = live(signed_in_conn(user), ~p"/developer/clients/new")

      view
      |> form("#client-form",
        client: %{
          client_name: "Scoped App",
          redirect_uris: "https://app.example.com/auth/callback",
          scope_email: "false",
          scope_profile: "true",
          scope_mcp: "true"
        }
      )
      |> render_submit()

      {:ok, client} = Clients.fetch_by_name(user, "Scoped App")
      assert client.scope == "openid profile mcp"
    end

    test "requires a name and at least one redirect URI" do
      {user, _developer} = create_developer_account("console-required@example.com")

      {:ok, view, _html} = live(signed_in_conn(user), ~p"/developer/clients/new")

      html =
        view
        |> form("#client-form", client: %{client_name: "", redirect_uris: ""})
        |> render_submit()

      assert html =~ "客户端名称不能为空"
      assert html =~ "至少填写一个回调地址"
      assert [] == Clients.list(user)
    end
  end

  describe "editing a client" do
    test "the owner updates the name and redirect URIs" do
      {user, developer} = create_developer_account("console-edit@example.com")
      client = register_client(developer, %{client_name: "Before"})

      {:ok, view, _html} =
        live(signed_in_conn(user), ~p"/developer/clients/#{client.id}")

      view
      |> form("#client-form",
        client: %{
          client_name: "After",
          redirect_uris: "https://after.example.com/callback"
        }
      )
      |> render_submit()

      assert has_element?(view, "#client-id", client.id)

      {:ok, reloaded} = Clients.fetch_by_id(user, client.id)
      assert reloaded.client_name == "After"
      assert reloaded.redirect_uris == ["https://after.example.com/callback"]
    end

    test "the scope checkboxes update the client scope" do
      {user, developer} = create_developer_account("console-edit-scope@example.com")

      client =
        register_client(developer, %{client_name: "Scope edit", scope: "openid email"})

      {:ok, view, _html} =
        live(signed_in_conn(user), ~p"/developer/clients/#{client.id}")

      view
      |> form("#client-form",
        client: %{
          client_name: client.client_name,
          redirect_uris: Enum.join(client.redirect_uris, "\n"),
          scope_email: "false",
          scope_profile: "true",
          scope_mcp: "false"
        }
      )
      |> render_submit()

      {:ok, reloaded} = Clients.fetch_by_id(user, client.id)
      assert reloaded.scope == "openid profile"
    end

    test "shows a duplicate name as a field error" do
      {user, _developer} = create_developer_account("console-edit-duplicate@example.com")
      taken = register_client(user, %{client_name: "Taken"})
      client = register_client(user, %{client_name: "Other"})

      {:ok, view, _html} =
        live(signed_in_conn(user), ~p"/developer/clients/#{client.id}")

      html =
        view
        |> form("#client-form",
          client: %{
            client_name: taken.client_name,
            redirect_uris: Enum.join(client.redirect_uris, "\n"),
            scope_email: "true",
            scope_profile: "false",
            scope_mcp: "false"
          }
        )
        |> render_submit()

      assert html =~ "already has a client with this name"

      {:ok, reloaded} = Clients.fetch_by_id(user, client.id)
      assert reloaded.client_name == "Other"
    end

    test "disables and re-enables a client from the detail page" do
      {user, developer} = create_developer_account("console-lifecycle@example.com")
      client = register_client(developer, %{client_name: "Toggle"})

      {:ok, view, _html} = live(signed_in_conn(user), ~p"/developer/clients/#{client.id}")

      assert has_element?(view, "#client-status-active")
      assert has_element?(view, "#disable-client")

      view |> element("#disable-client") |> render_click()
      assert has_element?(view, "#disable-dialog")

      view |> element("#disable-cancel") |> render_click()
      refute has_element?(view, "#disable-dialog")

      view |> element("#disable-client") |> render_click()
      view |> element("#disable-confirm") |> render_click()

      assert has_element?(view, "#client-status-disabled")
      assert has_element?(view, "#enable-client")
      assert %DateTime{} = elem(Clients.fetch_by_id(user, client.id), 1).disabled_at

      view |> element("#enable-client") |> render_click()

      assert has_element?(view, "#client-status-active")
      assert is_nil(elem(Clients.fetch_by_id(user, client.id), 1).disabled_at)
    end

    test "another developer's client is treated as not found" do
      {_owner_user, owner_developer} =
        create_developer_account("console-owner@example.com")

      client = register_client(owner_developer, %{client_name: "Private"})
      {other_user, _other_developer} = create_developer_account("console-intruder@example.com")

      assert {:error, {:live_redirect, %{to: "/developer/clients"}}} =
               live(signed_in_conn(other_user), ~p"/developer/clients/#{client.id}")
    end
  end

  describe "navigation" do
    test "developers see the console link" do
      {user, _developer} = create_developer_account("console-nav@example.com")

      html =
        signed_in_conn(user)
        |> get(~p"/")
        |> html_response(200)

      assert html =~ ~s(id="nav-developer-console")
    end

    test "plain users do not see the console link" do
      user = create_user("console-nav-plain@example.com", :user)

      html =
        signed_in_conn(user)
        |> get(~p"/")
        |> html_response(200)

      refute html =~ ~s(id="nav-developer-console")
    end
  end
end

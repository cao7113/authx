defmodule AuthxWeb.Developer.ApiKeysLiveTest do
  use AuthxWeb.ConnCase, async: false

  import Authx.Fixtures
  import Phoenix.LiveViewTest

  alias Authx.Accounts.ApiKeys

  defp signed_in_conn(user), do: build_conn() |> sign_in_user(user)

  defp expires_at, do: DateTime.add(DateTime.utc_now(), 90, :day)

  describe "access control" do
    test "redirects anonymous users to sign-in" do
      assert {:error, {:redirect, %{to: "/sign-in"}}} =
               live(build_conn(), ~p"/developer/api-keys")
    end

    test "redirects plain users away" do
      user = create_user("api-keys-plain@example.com", :user)

      assert {:error, {:redirect, %{to: "/"}}} =
               live(signed_in_conn(user), ~p"/developer/api-keys")
    end

    test "allows an active developer" do
      {user, _developer} = create_developer_account("api-keys-dev@example.com")

      assert {:ok, _view, _html} = live(signed_in_conn(user), ~p"/developer/api-keys")
    end
  end

  describe "creating" do
    test "shows the plaintext once and lists the new key" do
      {user, _developer} = create_developer_account("api-keys-create@example.com")

      {:ok, view, _html} = live(signed_in_conn(user), ~p"/developer/api-keys")

      html =
        view
        |> form("#api-key-form", api_key: %{name: "CI deploy", expires_in: "90"})
        |> render_submit()

      assert html =~ "新的 API Key"
      assert html =~ "authx_"
      assert [key] = ApiKeys.list_api_keys(user)
      assert key.name == "CI deploy"
      assert has_element?(view, "#api_keys-#{key.id}", "CI deploy")
      assert has_element?(view, "#delete-api-key-#{key.id}")

      view |> element("#dismiss-api-key") |> render_click()
      refute has_element?(view, "#new-api-key-panel")
    end

    test "shows a field error for a duplicate name" do
      {user, _developer} = create_developer_account("api-keys-duplicate@example.com")

      assert {:ok, {_api_key, _plaintext}} =
               ApiKeys.create_api_key(user, %{name: "CI deploy", expires_at: expires_at()})

      {:ok, view, _html} = live(signed_in_conn(user), ~p"/developer/api-keys")

      html =
        view
        |> form("#api-key-form", api_key: %{name: "CI deploy", expires_in: "90"})
        |> render_submit()

      assert html =~ "already has an API key with this name"
      assert [_] = ApiKeys.list_api_keys(user)
    end

    test "requires a name" do
      {user, _developer} = create_developer_account("api-keys-required@example.com")

      {:ok, view, _html} = live(signed_in_conn(user), ~p"/developer/api-keys")

      html =
        view
        |> form("#api-key-form", api_key: %{name: "", expires_in: "90"})
        |> render_submit()

      assert html =~ "请填写 API Key 名称"
      assert [] = ApiKeys.list_api_keys(user)
    end
  end

  describe "deleting" do
    test "deletes a key after confirmation" do
      {user, _developer} = create_developer_account("api-keys-delete@example.com")

      assert {:ok, {api_key, _plaintext}} =
               ApiKeys.create_api_key(user, %{name: "Cleanup", expires_at: expires_at()})

      {:ok, view, _html} = live(signed_in_conn(user), ~p"/developer/api-keys")

      assert has_element?(view, "#delete-api-key-#{api_key.id}")
      refute has_element?(view, "#delete-api-key-dialog")

      view |> element("#delete-api-key-#{api_key.id}") |> render_click()

      assert has_element?(view, "#delete-api-key-dialog", "删除 API Key Cleanup")

      view |> element("#delete-api-key-cancel") |> render_click()
      refute has_element?(view, "#delete-api-key-dialog")

      view |> element("#delete-api-key-#{api_key.id}") |> render_click()
      html = view |> element("#delete-api-key-confirm") |> render_click()

      assert html =~ "已删除 API Key Cleanup"
      assert [] = ApiKeys.list_api_keys(user)
      refute has_element?(view, "#api_keys-#{api_key.id}")
    end
  end
end

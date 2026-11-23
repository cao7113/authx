defmodule AuthxWeb.Auth.AdminHelperTest do
  use AuthxWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Authx.Accounts.User
  alias Authx.Ops

  test "only administrators see and access management tools", %{conn: conn} do
    admin = create_user("admin-access@example.com")
    member = create_user("member-access@example.com")
    assert {:ok, _} = Ops.bootstrap_admin_user(to_string(admin.email))

    for path <- ["/admin", "/admin/dashboard", "/admin/dashboard/home", "/oban"] do
      assert redirected_to(get(conn, path)) == "/"
      assert redirected_to(get(signed_in_conn(member), path)) == "/sign-in"
    end

    guest = conn |> get("/") |> html_response(200) |> LazyHTML.from_document()

    member_home =
      member |> signed_in_conn() |> get("/") |> html_response(200) |> LazyHTML.from_document()

    admin_home =
      admin |> signed_in_conn() |> get("/") |> html_response(200) |> LazyHTML.from_document()

    assert Enum.empty?(guest["#admin-tools"])
    assert Enum.empty?(member_home["#admin-tools"])
    assert LazyHTML.attribute(admin_home["#admin-dashboard-link"], "href") == ["/admin"]
    assert LazyHTML.attribute(admin_home["#live-dashboard-link"], "href") == ["/admin/dashboard"]
    assert LazyHTML.attribute(admin_home["#oban-dashboard-link"], "href") == ["/oban"]
    assert LazyHTML.text(admin_home["#nav-user-email"]) == "admin-access@example.com"
    assert String.trim(LazyHTML.text(admin_home["#nav-user-role"])) == "(admin)"

    assert LazyHTML.attribute(admin_home["#user-menu-options #nav-sign-out"], "href") == [
             "/sign-out"
           ]

    assert {:ok, _view, _html} = live(signed_in_conn(admin), "/admin")
    assert {:ok, _view, _html} = live(signed_in_conn(admin), "/admin/dashboard/home")
  end

  defp create_user(email) do
    {:ok, password} = AshAuthentication.BcryptProvider.hash("password123456")

    Ash.Seed.seed!(User, %{
      email: email,
      hashed_password: password,
      confirmed_at: DateTime.utc_now()
    })
  end

  defp signed_in_conn(user) do
    strategy = AshAuthentication.Info.strategy!(User, :password)

    {:ok, authenticated} =
      AshAuthentication.Strategy.action(
        strategy,
        :sign_in,
        %{email: user.email, password: "password123456"},
        []
      )

    build_conn()
    |> init_test_session(%{})
    |> AshAuthentication.Plug.Helpers.store_in_session(authenticated)
  end
end

defmodule Authx.AdminsTest do
  use Authx.DataCase, async: false

  alias Authx.Accounts.User
  alias Authx.Admins

  test "registration and direct Ash actions cannot grant admin privileges" do
    user = create_user("policy@example.com")

    changeset =
      Ash.Changeset.for_create(User, :register_with_password, %{
        email: "new@example.com",
        password: "password123456",
        password_confirmation: "password123456"
      })

    assert changeset.valid?
    assert {:error, %Ash.Error.Forbidden{}} = Admins.grant_admin(user, user)
  end

  defp create_user(email) do
    Ash.Seed.seed!(User, %{email: email, hashed_password: "test"})
  end
end

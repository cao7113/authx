defmodule Authx.Accounts.ApiKeys.FixedTest do
  use AuthxWeb.ConnCase, async: false

  import Authx.Fixtures

  alias Authx.Accounts.ApiKeys
  alias Authx.Accounts.ApiKeys.Fixed

  @json_api "application/vnd.api+json"

  setup do
    {user, developer} = create_developer_account("fixed-api-key@example.com")
    client = register_client(developer, %{client_name: "Fixed Key App"})

    %{user: user, client: client}
  end

  test "the derived key authenticates through /api/v1", %{user: user, client: client} do
    {api_key, plaintext} = Fixed.ensure!(user)

    assert api_key.id == Fixed.build().id
    assert String.starts_with?(plaintext, "authx_")

    conn =
      build_conn()
      |> put_req_header("authorization", "Bearer #{plaintext}")
      |> put_req_header("accept", @json_api)
      |> get("/api/v1/clients")

    assert conn.status == 200
    ids = Enum.map(Jason.decode!(conn.resp_body)["data"], & &1["id"])
    assert client.id in ids
  end

  test "is idempotent and keeps the same plaintext", %{user: user} do
    {first, plaintext} = Fixed.ensure!(user)
    {second, same_plaintext} = Fixed.ensure!(user)

    assert first.id == second.id
    assert plaintext == same_plaintext
    assert plaintext == Fixed.build().plaintext
  end

  test "recreates a deleted key with the same value", %{user: user} do
    {api_key, plaintext} = Fixed.ensure!(user)
    assert {:ok, _deleted} = ApiKeys.delete_api_key(user, api_key)

    {recreated, same_plaintext} = Fixed.ensure!(user)
    assert recreated.id == api_key.id
    assert same_plaintext == plaintext
  end

  test "a different seed derives a different key", %{user: user} do
    {_default, default_plaintext} = Fixed.ensure!(user)
    {_other, other_plaintext} = Fixed.ensure!(user, seed: "another-seed")

    refute other_plaintext == default_plaintext
    assert other_plaintext == Fixed.build(seed: "another-seed").plaintext
  end

  test "ensure_for_email!/1 resolves the owner", %{user: user} do
    {api_key, _plaintext} = Fixed.ensure_for_email!(user.email)
    assert api_key.user_id == user.id

    assert_raise ArgumentError, fn ->
      Fixed.ensure_for_email!("missing@example.com")
    end
  end
end

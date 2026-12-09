defmodule Authx.Accounts.ApiKeysTest do
  use Authx.DataCase, async: false

  import Authx.Fixtures

  alias Authx.Accounts.ApiKeys
  alias Authx.Audit.Event

  defp expires_at(days \\ 90), do: DateTime.add(DateTime.utc_now(), days, :day)

  describe "creating" do
    test "creates a key for the acting developer and exposes the plaintext once" do
      {user, _developer} = create_developer_account("api-key-owner@example.com")

      assert {:ok, {api_key, plaintext}} =
               ApiKeys.create_api_key(user, %{name: "CI", expires_at: expires_at()})

      assert api_key.user_id == user.id
      assert api_key.name == "CI"
      assert String.starts_with?(plaintext, "authx_")
      refute plaintext == api_key.api_key_hash
      assert api_key.__metadata__.plaintext_api_key == plaintext
      assert [listed] = ApiKeys.list_api_keys(user)
      assert listed.id == api_key.id
    end

    test "plain users cannot create API keys" do
      user = create_user("api-key-plain@example.com", :user)

      assert {:error, %Ash.Error.Forbidden{}} =
               ApiKeys.create_api_key(user, %{name: "Nope", expires_at: expires_at()})
    end

    test "user_id cannot be supplied as input" do
      {user, _developer} = create_developer_account("api-key-actor@example.com")
      other = create_user("api-key-other@example.com", :user)

      assert {:error, %Ash.Error.Invalid{}} =
               ApiKeys.create_api_key(user, %{
                 name: "Owned",
                 expires_at: expires_at(),
                 user_id: other.id
               })
    end

    test "records an audit event without the plaintext or hash" do
      {user, _developer} = create_developer_account("api-key-audit@example.com")

      assert {:ok, {api_key, plaintext}} =
               ApiKeys.create_api_key(user, %{name: "Audited", expires_at: expires_at()})

      assert {:ok, events} = Ash.read(Event, authorize?: false)

      event = Enum.find(events, &(&1.event == "api_key.created" and &1.target_id == api_key.id))

      assert event.actor_user_id == user.id
      assert event.metadata["name"] == "Audited"
      refute Jason.encode!(event.metadata) =~ plaintext
    end
  end

  describe "names" do
    test "a user cannot create two keys with the same name" do
      {user, _developer} = create_developer_account("api-key-name-duplicate@example.com")

      assert {:ok, {_api_key, _plaintext}} =
               ApiKeys.create_api_key(user, %{name: "CI", expires_at: expires_at()})

      assert {:error, %Ash.Error.Invalid{} = error} =
               ApiKeys.create_api_key(user, %{name: "CI", expires_at: expires_at()})

      assert Enum.any?(error.errors, &match?(%{field: :name}, &1))
      assert [_] = ApiKeys.list_api_keys(user)
    end

    test "different users may use the same key name" do
      {first, _developer} = create_developer_account("api-key-name-first@example.com")
      {second, _developer} = create_developer_account("api-key-name-second@example.com")

      assert {:ok, {_key, _plaintext}} =
               ApiKeys.create_api_key(first, %{name: "CI", expires_at: expires_at()})

      assert {:ok, {_key, _plaintext}} =
               ApiKeys.create_api_key(second, %{name: "CI", expires_at: expires_at()})
    end
  end

  describe "deleting" do
    test "deletes a key and frees its name" do
      {user, _developer} = create_developer_account("api-key-delete@example.com")

      assert {:ok, {api_key, _plaintext}} =
               ApiKeys.create_api_key(user, %{name: "Cleanup", expires_at: expires_at()})

      assert {:ok, deleted} = ApiKeys.delete_api_key(user, api_key)
      assert deleted.id == api_key.id
      assert [] = ApiKeys.list_api_keys(user)

      assert {:ok, {_reused, _plaintext}} =
               ApiKeys.create_api_key(user, %{name: "Cleanup", expires_at: expires_at()})
    end

    test "deletes an expired key" do
      {user, _developer} = create_developer_account("api-key-delete-expired@example.com")

      assert {:ok, {api_key, _plaintext}} =
               ApiKeys.create_api_key(user, %{
                 name: "Expired",
                 expires_at: DateTime.add(DateTime.utc_now(), -1, :day)
               })

      assert {:ok, _deleted} = ApiKeys.delete_api_key(user, api_key)
      assert [] = ApiKeys.list_api_keys(user)
    end

    test "deletes an active key" do
      {user, _developer} = create_developer_account("api-key-delete-active@example.com")

      assert {:ok, {api_key, _plaintext}} =
               ApiKeys.create_api_key(user, %{name: "Active", expires_at: expires_at()})

      assert {:ok, _deleted} = ApiKeys.delete_api_key(user, api_key)
      assert [] = ApiKeys.list_api_keys(user)
    end

    test "another user cannot delete the key" do
      {user, _developer} = create_developer_account("api-key-delete-owner@example.com")
      other = create_user("api-key-delete-other@example.com", :user)

      assert {:ok, {api_key, _plaintext}} =
               ApiKeys.create_api_key(user, %{name: "Private", expires_at: expires_at()})

      assert {:error, %Ash.Error.Forbidden{}} = ApiKeys.delete_api_key(other, api_key)
      assert [_] = ApiKeys.list_api_keys(user)
    end

    test "an API key cannot create or delete API keys" do
      {user, _developer} = create_developer_account("api-key-delete-self@example.com")

      assert {:ok, {api_key, _plaintext}} =
               ApiKeys.create_api_key(user, %{name: "Self delete", expires_at: expires_at()})

      api_key_actor = Ash.Resource.set_metadata(user, %{using_api_key?: true, api_key: api_key})

      assert {:error, %Ash.Error.Forbidden{}} =
               ApiKeys.create_api_key(api_key_actor, %{
                 name: "Spawned",
                 expires_at: expires_at()
               })

      assert {:error, %Ash.Error.Forbidden{}} = ApiKeys.delete_api_key(api_key_actor, api_key)
      assert [_] = ApiKeys.list_api_keys(user)
    end

    test "records a deletion audit event without the plaintext or hash" do
      {user, _developer} = create_developer_account("api-key-delete-audit@example.com")

      assert {:ok, {api_key, plaintext}} =
               ApiKeys.create_api_key(user, %{name: "Audited delete", expires_at: expires_at()})

      assert {:ok, _deleted} = ApiKeys.delete_api_key(user, api_key)

      assert {:ok, events} = Ash.read(Event, authorize?: false)

      event =
        Enum.find(
          events,
          &(&1.event == "api_key.deleted" and &1.target_id == api_key.id)
        )

      assert event.actor_user_id == user.id
      assert event.metadata["name"] == "Audited delete"
      refute Jason.encode!(event.metadata) =~ plaintext
      assert Map.keys(event.metadata) == ["name"]
    end
  end

  describe "visibility" do
    test "fetch_api_key scopes to the owner" do
      {user, _developer} = create_developer_account("api-key-fetch@example.com")
      other = create_user("api-key-fetch-other@example.com", :user)

      assert {:ok, {api_key, _plaintext}} =
               ApiKeys.create_api_key(user, %{name: "Mine", expires_at: expires_at()})

      assert {:ok, found} = ApiKeys.fetch_api_key(user, api_key.id)
      assert found.id == api_key.id
      assert {:error, :not_found} = ApiKeys.fetch_api_key(other, api_key.id)
      assert {:error, :not_found} = ApiKeys.fetch_api_key(user, Ecto.UUID.generate())
      assert {:error, :not_found} = ApiKeys.fetch_api_key(user, "not-a-uuid")
    end

    test "api_key_hash is stored but never equals the plaintext" do
      {user, _developer} = create_developer_account("api-key-hash@example.com")

      assert {:ok, {api_key, plaintext}} =
               ApiKeys.create_api_key(user, %{name: "Hash", expires_at: expires_at()})

      assert is_binary(api_key.api_key_hash)
      refute api_key.api_key_hash == plaintext
    end
  end
end

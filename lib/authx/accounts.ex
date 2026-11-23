defmodule Authx.Accounts do
  require Ash.Query
  alias Authx.Accounts.User
  alias Authx.Accounts.Domain

  @type user_ref :: :uuid | String.t() | User.t()

  def fetch_user_by_ref(user_ref, opts \\ [])
  def fetch_user_by_ref(%User{} = user, _opts), do: {:ok, user}

  def fetch_user_by_ref(user_id, opts) when is_binary(user_id) do
    opts = Keyword.merge([domain: Domain, authorize?: false], opts)

    case Ecto.UUID.cast(user_id) do
      {:ok, uuid} ->
        User
        |> Ash.Query.filter(id == ^uuid)
        |> Ash.read_one(opts)

      :error ->
        User
        |> Ash.Query.for_read(:get_by_email, %{email: String.trim(user_id)})
        |> Ash.read_one(opts)
    end
  end

  def get_user(user_ref) do
    fetch_user_by_ref(user_ref)
    |> case do
      {:ok, result} -> result
      _err -> nil
    end
  end

  @doc "Registers a user with an email and password."
  def register_user(email, password) when is_binary(email) and is_binary(password) do
    User
    |> Ash.Changeset.for_create(:register_with_password, %{
      email: email,
      password: password,
      password_confirmation: password
    })
    |> Ash.create(domain: Domain)
  end
end

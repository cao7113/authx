defmodule Authx.Accounts.ApiKeys.Fixed do
  @moduledoc """
  A deterministically derived API key for local development and self-hosted
  deployments.

  AshAuthentication only generates random keys: the algorithm lives inside
  `AshAuthentication.Strategy.ApiKey.GenerateApiKey` and `AshAuthentication.Base`
  is private. To offer one stable key that scripts, dev tooling and deployment
  configuration can reference, this module mirrors that format.

  The format is therefore a library internal. `test/authx/api_keys/fixed_test.exs`
  authenticates the derived key through `/api/v1`, so an upstream change that
  breaks the format fails the suite instead of silently producing unusable keys.

  Configuration lives in `config :authx, :fixed_api_key` (see
  `config/runtime.exs`); each option can be overridden with an environment
  variable:

    * `id` — `AUTHX_FIXED_API_KEY_ID`, the record primary key
    * `seed` — `AUTHX_FIXED_API_KEY_SEED`, hashed into the token
    * `name` — `AUTHX_FIXED_API_KEY_NAME`, the user-facing label
    * `expires_at` — defaults to year 2150

  The row is written straight to the data layer with `Ash.Seed.seed!/3`, so
  regular creation policies do not run. `ensure!/2` records an `api_key.created`
  audit event when it creates the row.
  """

  require Ash.Query

  alias Authx.Accounts.ApiKey
  alias Authx.Accounts.User
  alias Authx.Audit

  @default_seed "authx-developer-default-fixed-api-key"
  @defaults [
    id: "00000000-0000-0000-0000-000000000001",
    name: "developer.fixed.api.key",
    expires_at: ~U[2150-01-01 00:00:00Z],
    seed: @default_seed
  ]

  @type key :: %{
          id: String.t(),
          name: String.t(),
          expires_at: DateTime.t(),
          hash: binary(),
          plaintext: String.t()
        }

  @doc "Configured options merged over the built-in defaults."
  @spec options(keyword()) :: keyword()
  def options(overrides \\ []) do
    :authx
    |> Application.get_env(:fixed_api_key, [])
    |> then(&Keyword.merge(@defaults, &1))
    |> Keyword.merge(overrides)
  end

  def config, do: options()

  @doc """
  Builds the key material without touching the database.

  Returns the canonical id, the plaintext key and the hash stored in the
  resource. The same options always produce the same key.
  """
  @spec build(keyword()) :: key()
  def build(opts \\ []) do
    opts = options(opts)
    assert_seed_configured!(opts)
    id = opts |> Keyword.fetch!(:id) |> to_string() |> cast_id!()

    token =
      :crypto.hash(:sha256, to_string(Keyword.fetch!(opts, :seed))) <>
        Ecto.UUID.dump!(id)

    %{
      id: id,
      name: to_string(Keyword.fetch!(opts, :name)),
      expires_at: Keyword.fetch!(opts, :expires_at),
      hash: :crypto.hash(:sha256, token),
      plaintext: encode(token)
    }
  end

  @doc """
  Ensures the configured key exists for `user`.

  Returns `{api_key, plaintext}`. The row is created when missing, reused when
  it already matches, and recreated when it belongs to another user or a
  different seed.
  """
  @spec ensure!(User.t(), keyword()) :: {ApiKey.t(), String.t()}
  def ensure!(%User{} = user, opts \\ []) do
    key = build(opts)

    existing =
      ApiKey
      |> Ash.Query.filter(id == ^key.id)
      |> Ash.read_one!(authorize?: false)

    cond do
      is_nil(existing) ->
        {seed!(user, key), key.plaintext}

      existing.api_key_hash == key.hash and existing.user_id == user.id ->
        {existing, key.plaintext}

      true ->
        Ash.destroy!(existing, action: :delete, authorize?: false)
        {seed!(user, key), key.plaintext}
    end
  end

  @doc """
  Looks up `email` and ensures the configured key for that user.

  Useful from a release: `bin/authx eval
  'Authx.Accounts.ApiKeys.Fixed.ensure_for_email!("admin@example.com")'`.
  """
  @spec ensure_for_email!(String.t() | Ash.CiString.t(), keyword()) :: {ApiKey.t(), String.t()}
  def ensure_for_email!(email, opts \\ []) do
    email = to_string(email)

    user =
      User
      |> Ash.Query.filter(email == ^email)
      |> Ash.read_one!(authorize?: false)

    if user do
      ensure!(user, opts)
    else
      raise ArgumentError, "no user with email #{inspect(email)}"
    end
  end

  defp seed!(user, key) do
    api_key =
      Ash.Seed.seed!(ApiKey, %{
        id: key.id,
        user_id: user.id,
        name: key.name,
        api_key_hash: key.hash,
        expires_at: key.expires_at
      })

    {:ok, _event} =
      Audit.record(%{
        event: "api_key.created",
        actor_user_id: user.id,
        subject_user_id: user.id,
        target_type: "api_key",
        target_id: api_key.id,
        metadata: %{
          "name" => api_key.name,
          "expires_at" => DateTime.to_iso8601(api_key.expires_at),
          "fixed" => true
        }
      })

    api_key
  end

  # The default seed is public in the source tree, so a derived key in
  # production would be guessable. Require an explicit seed there.
  defp assert_seed_configured!(opts) do
    if Application.get_env(:authx, :runtime_env) == :prod and
         to_string(Keyword.fetch!(opts, :seed)) == @default_seed do
      raise ArgumentError,
            "refusing to derive a fixed API key in production with the default seed; " <>
              "set AUTHX_FIXED_API_KEY_SEED (or config :authx, :fixed_api_key, seed: ...)"
    end
  end

  # Mirrors `AshAuthentication.Strategy.ApiKey.GenerateApiKey`'s output.
  defp encode(token) do
    middle = AshAuthentication.Base.encode62(token)
    crc32 = AshAuthentication.Base.encode62(:erlang.crc32(token))
    "authx_#{middle}_#{crc32}"
  end

  defp cast_id!(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> uuid
      :error -> raise ArgumentError, "invalid fixed API key id: #{inspect(id)}"
    end
  end
end

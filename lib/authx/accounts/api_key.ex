defmodule Authx.Accounts.ApiKey do
  @moduledoc """
  A programmatic API key owned by an `Authx.Accounts.User`.

  Keys are generated and verified by `AshAuthentication.Strategy.ApiKey`.
  Only the SHA-256 hash is stored; the plaintext key is available once, in
  `__metadata__.plaintext_api_key`, right after creation.

  Whether a key can do anything is decided by the target resource's policies.
  A key proves which user is acting; it does not grant developer access by
  itself.
  """

  use Ash.Resource,
    otp_app: :authx,
    domain: Authx.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table "api_keys"
    repo Authx.Repo
  end

  actions do
    defaults [:read]

    create :create do
      primary? true
      accept [:name, :expires_at]

      # Ownership comes from the authenticated actor, never from input.
      change {Authx.Accounts.Changes.SetApiKeyOwnerFromActor, []}

      # Names identify a key in the console, so they are unique per user.
      validate {Authx.Accounts.Validations.UniqueApiKeyNamePerUser, []}

      change {AshAuthentication.Strategy.ApiKey.GenerateApiKey,
              prefix: :authx, hash: :api_key_hash}
    end

    # Internal, unauthenticated bookkeeping used after a successful request.
    update :touch do
      require_atomic? false
      accept []
      change {Authx.Accounts.Changes.TouchApiKey, []}
    end

    # Permanently removes a key. The key stops authenticating immediately.
    destroy :delete do
      description "Permanently deletes an API key."
    end
  end

  policies do
    # Let AshAuthentication read the key during sign-in.
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if always()
    end

    # Phase 1: only an active developer may issue keys.
    policy action(:create) do
      forbid_unless Authx.Developers.Checks.ActiveDeveloper
      forbid_if AshAuthentication.Checks.UsingApiKey
      authorize_if expr(user_id == ^actor(:id))
    end

    # A user can only see their own key metadata.
    policy action(:read) do
      authorize_if expr(user_id == ^actor(:id))
    end

    # Deleting a key requires a browser session; an API key cannot delete
    # itself or any other key.
    policy action(:delete) do
      forbid_if AshAuthentication.Checks.UsingApiKey
      authorize_if expr(user_id == ^actor(:id))
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :name, :string do
      allow_nil? false
      default "API key"
      public? true
      description "Human-readable label chosen by the owner. Unique per user."
    end

    attribute :api_key_hash, :binary do
      allow_nil? false
      sensitive? true
      public? false
      description "SHA-256 hash of the generated token. Never exposed."
    end

    attribute :expires_at, :utc_datetime_usec do
      allow_nil? false
      public? true
    end

    attribute :last_used_at, :utc_datetime_usec do
      public? true
    end

    timestamps()
  end

  relationships do
    belongs_to :user, Authx.Accounts.User do
      allow_nil? false
      attribute_writable? false
    end
  end

  calculations do
    calculate :valid, :boolean, expr(expires_at > now())
  end

  identities do
    identity :unique_api_key, [:api_key_hash]
    identity :unique_api_key_name_per_user, [:user_id, :name]
  end
end

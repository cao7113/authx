defmodule Authx.Admins.Admin do
  use Ash.Resource,
    otp_app: :authx,
    domain: Authx.Admins.Domain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshAdmin.Resource]

  admin do
    label_field :user_email
    show_calculations [:user_email, :granted_by_email]
    table_columns [:id, :user_email, :granted_at, :granted_by_email]
  end

  postgres do
    table "admins"
    repo Authx.Repo
  end

  actions do
    defaults [:read]

    create :grant do
      accept [:user_id]
      change Authx.Admins.Changes.SetGrantedBy
    end
  end

  policies do
    policy action(:read) do
      authorize_if Authx.Admins.Checks.AdminCheck
    end

    policy action(:grant) do
      authorize_if Authx.Admins.Checks.AdminCheck
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :granted_at, :utc_datetime_usec do
      allow_nil? false
      default &DateTime.utc_now/0
    end

    create_timestamp :inserted_at
    update_timestamp :updated_at
  end

  relationships do
    belongs_to :user, Authx.Accounts.User do
      allow_nil? false
      attribute_writable? true
      primary_key? false
    end

    belongs_to :granted_by, Authx.Accounts.User do
      source_attribute :granted_by_user_id
      allow_nil? true
      attribute_writable? true
      primary_key? false
    end
  end

  calculations do
    calculate :user_email, :ci_string, expr(user.email)
    calculate :granted_by_email, :ci_string, expr(granted_by.email)
  end

  identities do
    identity :unique_user, [:user_id]
  end
end

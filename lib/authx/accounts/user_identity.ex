defmodule Authx.Accounts.UserIdentity do
  use Ash.Resource,
    otp_app: :authx,
    domain: Authx.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshAuthentication.UserIdentity]

  user_identity do
    user_resource Authx.Accounts.User
  end

  postgres do
    table "user_identities"
    repo Authx.Repo
  end

  actions do
    defaults [:read]
  end

  policies do
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if always()
    end
  end
end

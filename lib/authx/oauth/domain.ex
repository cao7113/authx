defmodule Authx.Oauth.Domain do
  use Ash.Domain, otp_app: :authx, extensions: [AshAdmin.Domain, AshJsonApi.Domain]

  admin do
    show? true

    show_resources [
      Authx.Oauth.Resources.Client,
      Authx.Oauth.Resources.Consent
    ]
  end

  json_api do
    error_handler {AuthxWeb.ApiErrorHandler, :handle_error, []}
  end

  resources do
    resource Authx.Oauth.Resources.Client
    resource Authx.Oauth.Resources.Consent
    resource Authx.Oauth.Resources.AuthorizationCode
    resource Authx.Oauth.Resources.RefreshToken
  end
end

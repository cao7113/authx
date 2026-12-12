defmodule Authx.Oauth.Server do
  @moduledoc """
  Unified OAuth 2.1 and OpenID Connect (OIDC) authorization-server configuration.

  Serves both OIDC Relying Parties (`openid`, `email`, `profile`) and OAuth 2.1 /
  MCP clients (`mcp`) from a single server instance; per-client scope
  restrictions and consent enforcement isolate access between client types.

  See `AshAuthentication.Oauth2Server` for all options:
  - https://ash-authentication-oauth2-server.hexdocs.pm/0.5.0/AshAuthentication.Oauth2Server.html
  """

  use AshAuthentication.Oauth2Server,
    otp_app: :authx,
    issuer_url: {Authx.Secrets, []},
    resource_url: {Authx.Secrets, []},
    signing_secret: {Authx.Secrets, []},
    # resources
    user_resource: Authx.Accounts.User,
    client_resource: Authx.Oauth.Resources.Client,
    authorization_code_resource: Authx.Oauth.Resources.AuthorizationCode,
    refresh_token_resource: Authx.Oauth.Resources.RefreshToken,
    consent_resource: Authx.Oauth.Resources.Consent,
    # OIDC scopes + MCP resource scope
    scopes: ["openid", "email", "profile", "mcp"],
    # 客户端必须归属于某个 developer，而动态注册只能证明持有共享令牌，
    # 无法证明开发者身份；因此关闭 DCR 与 CIMD，客户端由开发者领域 action
    # （开发者控制台）创建。
    dcr_enabled?: false,
    cimd_enabled?: false,
    sign_in_path: "/sign-in"
end

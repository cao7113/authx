defmodule AuthxWeb.ApiRouter do
  @moduledoc """
  JSON:API surface for developer automation.

  Mounted at `/api/v1` behind API key authentication. Only explicitly defined
  routes are exposed; responses use JSON:API and are limited by `default_fields`
  on each route.
  """

  use AshJsonApi.Router,
    domains: [Authx.Oauth.Domain],
    prefix: "/api/v1",
    open_api: "/open_api",
    open_api_title: "Authx Client API",
    open_api_version: "1.0.0",
    phoenix_endpoint: AuthxWeb.Endpoint
end

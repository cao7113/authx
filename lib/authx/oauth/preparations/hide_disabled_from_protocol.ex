defmodule Authx.Oauth.Preparations.HideDisabledFromProtocol do
  @moduledoc """
  Hides disabled clients from OAuth/OIDC protocol interactions.

  The authorization and token endpoints load the client with
  `Ash.get(client_resource, client_id, context: %{private: %{ash_authentication?: true}})`,
  so this preparation only filters when that marker is present. A disabled
  client is then indistinguishable from an unknown `client_id` and the protocol
  rejects the request with `invalid_client`.

  Console and `/settings/apps` reads run without that context and keep seeing
  disabled clients, so the state stays visible and can be reversed.
  """

  use Ash.Resource.Preparation

  require Ash.Query

  @impl true
  def prepare(query, _opts, %{source_context: source_context}) do
    if protocol_interaction?(source_context) do
      Ash.Query.filter(query, is_nil(disabled_at))
    else
      query
    end
  end

  defp protocol_interaction?(source_context) do
    match?(%{private: %{ash_authentication?: true}}, source_context)
  end
end

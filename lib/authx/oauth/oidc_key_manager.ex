defmodule Authx.Oauth.OidcKeyManager do
  @moduledoc """
  Manages RS256 signing keys and public key distribution for OIDC tokens.

  ## Future Optimization Notes
  1. **Replace `GenServer.call` with `:persistent_term`**:
     Keys are read-only after startup. Currently `public_key/0` and `sign/1`
     serialize through a single `GenServer` process; caching `{key, kid, public}`
     in `:persistent_term` at startup would allow lock-free concurrent reads and
     signing under high load.
  2. **Key Rotation (Multi-key JWKS)**:
     Currently only a single active keypair is maintained. To support zero-downtime
     key rotation, extend the state to hold a current signing key plus a list of
     previous public keys so `/oidc/jwks` can publish all valid verification keys.
  """
  use GenServer

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  def public_key, do: GenServer.call(__MODULE__, :public_key)
  def sign(claims), do: GenServer.call(__MODULE__, {:sign, claims})

  @impl true
  def init(nil) do
    key =
      case Application.get_env(:authx, :oidc_private_key_file) do
        nil ->
          if Application.get_env(:authx, :runtime_env) == :prod do
            raise "AUTHX_OIDC_PRIVATE_KEY_FILE must be configured in production"
          end

          JOSE.JWK.generate_key({:rsa, 2048})

        path ->
          key = path |> File.read!() |> JOSE.JWK.from_pem()
          {_, params} = JOSE.JWK.to_map(key)

          unless params["kty"] == "RSA" and is_binary(params["d"]) do
            raise "OIDC private key must be an RSA private key"
          end

          key
      end

    kid = JOSE.JWK.thumbprint(key)
    {_, public} = key |> JOSE.JWK.to_public() |> JOSE.JWK.to_map()

    {:ok,
     %{
       key: key,
       kid: kid,
       public: Map.merge(public, %{"kid" => kid, "use" => "sig", "alg" => "RS256"})
     }}
  end

  @impl true
  def handle_call(:public_key, _from, state), do: {:reply, state.public, state}

  def handle_call({:sign, claims}, _from, state) do
    {_, token} =
      JOSE.JWT.sign(state.key, %{"alg" => "RS256", "kid" => state.kid}, claims)
      |> JOSE.JWS.compact()

    {:reply, token, state}
  end
end

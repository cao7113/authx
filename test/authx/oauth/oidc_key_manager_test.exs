defmodule Authx.Oauth.OidcKeyManagerTest do
  use ExUnit.Case, async: false

  alias Authx.Oauth.OidcKeyManager

  @tag :tmp_dir
  test "a configured private key keeps tokens verifiable across restarts", %{tmp_dir: dir} do
    path = Path.join(dir, "oidc.pem")
    key = JOSE.JWK.generate_key({:rsa, 2048})
    {_, pem} = JOSE.JWK.to_pem(key)
    File.write!(path, pem)

    previous = Application.get_env(:authx, :oidc_private_key_file)
    Application.put_env(:authx, :oidc_private_key_file, path)

    on_exit(fn ->
      if previous do
        Application.put_env(:authx, :oidc_private_key_file, previous)
      else
        Application.delete_env(:authx, :oidc_private_key_file)
      end
    end)

    assert {:ok, first} = OidcKeyManager.init(nil)

    assert {:reply, token, _} =
             OidcKeyManager.handle_call({:sign, %{"sub" => "user"}}, self(), first)

    assert {:ok, restarted} = OidcKeyManager.init(nil)
    assert {:reply, public, _} = OidcKeyManager.handle_call(:public_key, self(), restarted)
    assert {true, _, _} = JOSE.JWT.verify_strict(JOSE.JWK.from_map(public), ["RS256"], token)
  end

  test "refuses to auto-generate a key in production" do
    previous_key = Application.get_env(:authx, :oidc_private_key_file)
    previous_env = Application.get_env(:authx, :runtime_env)
    Application.delete_env(:authx, :oidc_private_key_file)
    Application.put_env(:authx, :runtime_env, :prod)

    on_exit(fn ->
      restore_env(:oidc_private_key_file, previous_key)
      restore_env(:runtime_env, previous_env)
    end)

    assert_raise RuntimeError, ~r/AUTHX_OIDC_PRIVATE_KEY_FILE must be configured/, fn ->
      OidcKeyManager.init(nil)
    end
  end

  defp restore_env(key, previous) do
    if previous do
      Application.put_env(:authx, key, previous)
    else
      Application.delete_env(:authx, key)
    end
  end
end

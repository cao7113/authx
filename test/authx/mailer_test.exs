defmodule Authx.MailerTest do
  use ExUnit.Case, async: false

  test "local mailbox preview requires development routes" do
    old_dev_routes = Application.get_env(:authx, :dev_routes, :missing)
    old_swoosh_local = Application.get_env(:swoosh, :local, :missing)
    old_mailer = Application.get_env(:authx, Authx.Mailer, :missing)

    on_exit(fn ->
      restore_env(:authx, :dev_routes, old_dev_routes)
      restore_env(:swoosh, :local, old_swoosh_local)
      restore_env(:authx, Authx.Mailer, old_mailer)
    end)

    Application.put_env(:swoosh, :local, true)
    Application.put_env(:authx, Authx.Mailer, adapter: Swoosh.Adapters.Local)
    Application.put_env(:authx, :dev_routes, false)

    refute Authx.Mailer.local_preview?()

    Application.put_env(:authx, :dev_routes, true)

    assert Authx.Mailer.local_preview?()
  end

  defp restore_env(app, key, :missing), do: Application.delete_env(app, key)
  defp restore_env(app, key, value), do: Application.put_env(app, key, value)
end

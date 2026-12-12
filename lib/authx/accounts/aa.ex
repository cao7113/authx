defmodule Authx.Accounts.Aa do
  @moduledoc """
  AshAuthentication helpers
  """

  def strategy_config(s \\ :github) do
    Authx.Secrets.user_strategy_config(s)
  end

  def strategy_info(s \\ :github) do
    AshAuthentication.Info.strategy!(Authx.Accounts.User, s)
  end
end

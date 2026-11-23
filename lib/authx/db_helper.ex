defmodule Authx.DbHelper do
  @moduledoc """
  Shared database helpers for Authx.
  """

  alias Authx.Repo

  @doc "Runs `fun` under a PostgreSQL transaction-level advisory lock."
  def with_advisory_lock(lock_key, fun) when is_integer(lock_key) and is_function(fun, 0) do
    Repo.transaction(fn ->
      Ecto.Adapters.SQL.query!(Repo, "SELECT pg_advisory_xact_lock($1)", [lock_key])
      fun.()
    end)
    |> case do
      {:ok, result} -> result
      {:error, error} -> {:error, error}
    end
  end
end

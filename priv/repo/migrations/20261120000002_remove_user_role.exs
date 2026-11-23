defmodule Authx.Repo.Migrations.RemoveUserRole do
  use Ecto.Migration

  def change do
    alter table(:users) do
      remove :role
    end
  end
end

defmodule Authx.Repo.Migrations.CreateAdmins do
  use Ecto.Migration

  def change do
    create table(:admins, primary_key: false) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true

      add :granted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :user_id, references(:users, type: :uuid, on_delete: :restrict), null: false
      add :granted_by_user_id, references(:users, type: :uuid, on_delete: :nilify_all)
    end

    create unique_index(:admins, [:user_id], name: :admins_unique_user_index)
  end
end

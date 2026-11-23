defmodule Authx.Repo.Migrations.BackfillAdmins do
  use Ecto.Migration

  def up do
    execute """
    INSERT INTO admins (id, user_id, granted_at, inserted_at, updated_at)
    SELECT gen_random_uuid(), id, (now() AT TIME ZONE 'utc'), (now() AT TIME ZONE 'utc'), (now() AT TIME ZONE 'utc')
    FROM users
    WHERE role = 'admin'
    ON CONFLICT (user_id) DO NOTHING
    """
  end

  def down do
    execute """
    DELETE FROM admins
    WHERE user_id IN (SELECT id FROM users WHERE role = 'admin')
    """
  end
end

defmodule Authx.Developers.Domain do
  use Ash.Domain, otp_app: :authx, extensions: [AshAdmin.Domain]

  admin do
    show? true
  end

  resources do
    resource Authx.Developers.Developer
  end
end

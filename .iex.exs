alias Authx.Accounts
alias Authx.Accounts.User
alias Authx.Developers, as: Devs
alias Authx.Admins
alias Authx.Admins.Admin
alias Authx.Oauth

alias Authx.Ops
alias Authx.Mailer

# helper vars
admin_email = System.get_env("ADMIN_EMAIL", "admin@l.h")
auser = admin = Accounts.get_user(admin_email)

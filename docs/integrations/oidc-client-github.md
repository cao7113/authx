# Github client app

mix ash_authentication.add_strategy github

* GitHub OAuth setup:
  
  1. Go to https://github.com/settings/developers
  2. Click "New OAuth App"
  3. Set the callback URL to: http://localhost:4000/auth/user/github/callback

The register action takes two arguments, user_info and the oauth_tokens.

user_info contains the GET /user response from GitHub which you can use to populate your user attributes as needed.
oauth_tokens contains the POST /login/oauth/access_token response from GitHub
you may want to store these if you intend to call the GitHub API on behalf of the user.

## local-dev
- https://github.com/settings/applications/4045913
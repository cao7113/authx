defmodule Authx.Oauth.Validations.SupportedConfig do
  @moduledoc """
  Rejects client configuration this authorization server cannot honour.

  Only the authorization-code flow with the `code` response type is
  implemented, and only the scopes the two servers publish are accepted:
  `openid`, `email` and `profile` for the OIDC server, and `mcp` for the
  generic OAuth server. Anything else would register a client that can never
  complete a login, so it fails at write time instead.

  The check runs on the resource actions, so the developer console, the
  JSON:API and the operational entry points all enforce the same values.
  `grant_types`, `response_types` and `scope` may be absent; a missing value is
  left to the attribute's own validation.
  """

  use Ash.Resource.Validation

  @grant_types ~w(authorization_code)
  @response_types ~w(code)
  @scopes ~w(openid email profile mcp)

  @doc "The grant types the authorization server implements."
  def grant_types, do: @grant_types

  @doc "The response types the authorization server implements."
  def response_types, do: @response_types

  @doc "The scopes the authorization server can issue."
  def scopes, do: @scopes

  @impl true
  def validate(changeset, _opts, _context) do
    case supported_config_errors(changeset) do
      [] -> :ok
      errors -> {:error, errors}
    end
  end

  # Errors are keyword lists so Ash resolves `field:` to the right error class.
  # A list of keyword lists is not itself a keyword list, so Ash reduces them
  # into one error per field.

  defp supported_config_errors(changeset) do
    []
    |> check_values(changeset, :grant_types, @grant_types)
    |> check_values(changeset, :response_types, @response_types)
    |> check_scope(changeset)
  end

  defp check_values(errors, changeset, field, supported) do
    case Ash.Changeset.get_attribute(changeset, field) do
      nil ->
        errors

      values when is_list(values) ->
        case Enum.reject(values, &(&1 in supported)) do
          [] -> errors
          unsupported -> errors ++ [unsupported_error(field, supported, unsupported)]
        end

      value ->
        errors ++ [[field: field, message: "must be a list of strings, got: #{inspect(value)}"]]
    end
  end

  defp check_scope(errors, changeset) do
    case Ash.Changeset.get_attribute(changeset, :scope) do
      nil ->
        errors

      scope when is_binary(scope) ->
        case scope |> String.split(" ", trim: true) |> Enum.reject(&(&1 in @scopes)) do
          [] -> errors
          unsupported -> errors ++ [unsupported_error(:scope, @scopes, unsupported)]
        end

      value ->
        errors ++
          [[field: :scope, message: "must be a space-separated string, got: #{inspect(value)}"]]
    end
  end

  defp unsupported_error(field, supported, unsupported) do
    [
      field: field,
      message:
        "unsupported value(s) #{Enum.join(Enum.uniq(unsupported), ", ")}; " <>
          "supported: #{Enum.join(supported, ", ")}"
    ]
  end
end

defmodule AuthxWeb.Developer.ClientForm do
  @moduledoc """
  Shared helpers for the developer console's client forms.

  The console edits the client name, redirect URIs and which scopes the client
  may request. `openid` is always requested; the remaining supported scopes
  (`email`, `profile`, `mcp`) are opt-in. Grant types and response types stay
  fixed at the values the authorization server implements and are only shown
  read-only.
  """

  @input_class "mt-4 block w-full rounded-xl border border-[#d6dfd5] bg-white px-4 py-3 text-sm text-[#18271f] shadow-sm transition placeholder:text-[#a0aea2] focus:border-[#659776] focus:outline-none focus:ring-4 focus:ring-[#e5f1e2]"

  # `mcp` is not an OIDC scope; it is used by the generic OAuth server
  # (`Authx.Oauth.Server`). It is offered here so existing MCP clients keep
  # their scope when edited in the console.
  @optional_scopes ~w(email profile mcp)
  @scope_fields %{"email" => :scope_email, "profile" => :scope_profile, "mcp" => :scope_mcp}

  def input_class, do: @input_class

  def optional_scopes, do: @optional_scopes

  @doc false
  def scope_field(scope), do: Map.fetch!(@scope_fields, scope)

  defp scope_param(scope), do: "scope_" <> scope

  @doc false
  def scope_label("mcp"), do: "mcp（MCP 服务）"
  def scope_label(scope), do: scope

  def blank_params do
    %{
      "client_name" => "",
      "redirect_uris" => "",
      "scope_email" => "true",
      "scope_profile" => "false",
      "scope_mcp" => "false"
    }
  end

  def params_for(%{client_name: name, redirect_uris: uris} = client) do
    scopes = MapSet.new(String.split(client.scope || "openid email", " ", trim: true))

    %{
      "client_name" => name || "",
      "redirect_uris" => Enum.join(List.wrap(uris), "\n")
    }
    |> Map.merge(
      Map.new(@optional_scopes, fn scope ->
        {scope_param(scope), to_string(MapSet.member?(scopes, scope))}
      end)
    )
  end

  def params_from_form(params) do
    %{
      "client_name" => to_string(Map.get(params, "client_name", "")),
      "redirect_uris" => to_string(Map.get(params, "redirect_uris", ""))
    }
    |> Map.merge(
      Map.new(@optional_scopes, fn scope ->
        key = scope_param(scope)
        {key, to_string(Map.get(params, key, "false"))}
      end)
    )
  end

  def client_name(params) do
    params |> Map.get("client_name", "") |> to_string() |> String.trim()
  end

  def redirect_uris(params) do
    params
    |> Map.get("redirect_uris", "")
    |> to_string()
    |> String.split(~r/\r?\n/)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  @doc """
  Builds the `scope` string from the checkbox params.

  `openid` is always included: it is the scope that makes the request an OIDC
  request, and the authorization endpoint rejects requests without it.
  """
  def scope(params) do
    ["openid"]
    |> then(fn scopes ->
      Enum.reduce(@optional_scopes, scopes, fn scope, acc ->
        if checked?(params, scope_param(scope)), do: acc ++ [scope], else: acc
      end)
    end)
    |> Enum.join(" ")
  end

  def build(params, error \\ nil) do
    %{
      form:
        Phoenix.Component.to_form(params_from_form(params),
          as: :client,
          errors: field_errors(error)
        ),
      error_messages: error_messages(error)
    }
  end

  defp checked?(params, key), do: Map.get(params, key) in [true, "true"]

  defp field_errors(nil), do: []

  defp field_errors(%Ash.Error.Invalid{errors: errors}) do
    Enum.flat_map(errors, fn
      %{field: field, message: message}
      when is_atom(field) and is_binary(message) and not is_nil(field) ->
        [{field, {message, []}}]

      _ ->
        []
    end)
  end

  defp field_errors(_error), do: []

  defp error_messages(nil), do: []

  defp error_messages(%Ash.Error.Invalid{errors: errors}) do
    errors
    |> Enum.reject(&match?(%{field: field} when is_atom(field) and not is_nil(field), &1))
    |> Enum.map(&message/1)
  end

  defp error_messages(error), do: [message(error)]

  defp message(%{message: message}) when is_binary(message), do: message
  defp message(error), do: Exception.message(error)
end

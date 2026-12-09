defmodule AuthxWeb.ApiErrorHandler do
  @moduledoc """
  Maps Ash JSON:API validation failures to `422 Unprocessable Entity`.

  `AshJsonApi` turns every `:invalid` error class into `400`. Client
  registration errors (unsupported grant/response/scope, duplicate name,
  invalid redirect URI) are validation failures with a field pointer, which
  JSON:API renders as `422`. Request-shape errors keep their `400`.
  """

  @validation_codes ~w(invalid_attribute invalid)

  def handle_error(%AshJsonApi.Error{code: code, status_code: 400} = error, _context)
      when code in @validation_codes do
    %{error | status_code: 422}
  end

  def handle_error(error, _context), do: error
end

defmodule AuthxWeb.Developer.ApiKeysLive do
  @moduledoc """
  Lists, creates and deletes the signed-in developer's API keys.

  The plaintext key is only ever held in this LiveView's assigns right after
  creation. It is never stored, put in flash, or written to logs.
  """

  use AuthxWeb, :live_view

  alias Authx.Accounts.ApiKey
  alias Authx.Accounts.ApiKeys

  @expiry_options [{"30 天", "30"}, {"90 天", "90"}, {"365 天", "365"}]
  @select_class "mt-4 block w-full rounded-xl border border-[#d6dfd5] bg-white px-4 py-3 text-sm text-[#18271f] shadow-sm transition focus:border-[#659776] focus:outline-none focus:ring-4 focus:ring-[#e5f1e2]"

  @impl true
  def mount(_params, _session, socket) do
    keys = ApiKeys.list_api_keys(socket.assigns.current_user)

    {:ok,
     socket
     |> assign(:page_title, "API Keys")
     |> assign(:expiry_options, @expiry_options)
     |> assign(:select_class, @select_class)
     |> assign(:plaintext_api_key, nil)
     |> assign(:pending_delete, nil)
     |> assign(:empty?, keys == [])
     |> assign_form(blank_params())
     |> stream(:api_keys, keys)}
  end

  @impl true
  def handle_event("create", %{"api_key" => params}, socket) do
    name = params |> Map.get("name", "") |> to_string() |> String.trim()
    expires_in = expires_in(params)

    if name == "" do
      {:noreply,
       socket
       |> assign_form(params)
       |> put_flash(:error, "请填写 API Key 名称。")}
    else
      attrs = %{name: name, expires_at: DateTime.add(DateTime.utc_now(), expires_in, :day)}

      case ApiKeys.create_api_key(socket.assigns.current_user, attrs) do
        {:ok, {_api_key, plaintext}} ->
          {:noreply,
           socket
           |> assign_form(blank_params())
           |> assign(:plaintext_api_key, plaintext)
           |> reload_stream()
           |> put_flash(:info, "API Key 已创建，请立即保存。")}

        {:error, error} ->
          {:noreply,
           socket
           |> assign_form(params, error)
           |> put_flash(:error, error_message(error))}
      end
    end
  end

  def handle_event("dismiss_key", _params, socket) do
    {:noreply, assign(socket, :plaintext_api_key, nil)}
  end

  def handle_event("select_delete", %{"id" => api_key_id}, socket) do
    case ApiKeys.fetch_api_key(socket.assigns.current_user, api_key_id) do
      {:ok, api_key} ->
        {:noreply, assign(socket, :pending_delete, api_key)}

      {:error, :not_found} ->
        {:noreply,
         socket
         |> assign(:pending_delete, nil)
         |> put_flash(:error, "这个 API Key 不存在。")}

      {:error, _error} ->
        {:noreply, put_flash(socket, :error, "无法读取这个 API Key，请稍后再试。")}
    end
  end

  def handle_event("delete", _params, %{assigns: %{pending_delete: nil}} = socket) do
    {:noreply, put_flash(socket, :error, "没有待删除的 API Key，请重新选择。")}
  end

  def handle_event("delete", _params, socket) do
    case ApiKeys.delete_api_key(socket.assigns.current_user, socket.assigns.pending_delete) do
      {:ok, deleted} ->
        {:noreply,
         socket
         |> assign(:pending_delete, nil)
         |> reload_stream()
         |> put_flash(:info, "已删除 API Key #{deleted.name}。")}

      {:error, error} ->
        {:noreply,
         socket
         |> assign(:pending_delete, nil)
         |> put_flash(:error, error_message(error))}
    end
  end

  def handle_event("cancel_delete", _params, socket) do
    {:noreply, assign(socket, :pending_delete, nil)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div
        id="developer-api-keys-page"
        class="min-h-[calc(100vh-4.5rem)] bg-[#fafbf8] px-5 py-8 sm:px-8 lg:px-12"
      >
        <div class="mx-auto max-w-5xl">
          <header class="flex flex-wrap items-end justify-between gap-4">
            <div class="max-w-xl">
              <.link
                navigate={~p"/developer/clients"}
                id="back-to-clients"
                class="inline-flex items-center gap-1.5 text-sm font-semibold text-[#68766b] transition-colors hover:text-[#173b2a]"
              >
                <.icon name="hero-arrow-left" class="size-4" /> 返回客户端列表
              </.link>
              <p class="mt-5 text-xs font-semibold tracking-[0.14em] text-[#659776] uppercase">
                开发者控制台
              </p>
              <h1 class="mt-2 text-3xl font-semibold tracking-[-0.04em] text-[#18271f]">
                API Keys
              </h1>
              <p class="mt-2 text-sm leading-6 text-[#68766b]">
                用 API Key 从外部程序管理你自己的客户端。Key 只属于你，删除后立即失效。
              </p>
            </div>
          </header>

          <section
            :if={@plaintext_api_key}
            id="new-api-key-panel"
            class="mt-5 rounded-2xl border border-[#bcd6b5] bg-[#f0f8ed] p-5"
          >
            <p class="text-sm font-semibold text-[#1d4936]">新的 API Key（只显示一次）</p>
            <div class="mt-3 flex flex-col gap-2 sm:flex-row">
              <input
                id="new-api-key-value"
                type="text"
                readonly
                value={@plaintext_api_key}
                class="block w-full rounded-xl border border-[#bcd6b5] bg-white px-3 py-2.5 font-mono text-xs text-[#1d4936]"
              />
              <button
                id="copy-api-key"
                type="button"
                phx-hook=".CopyKey"
                data-value={@plaintext_api_key}
                class="shrink-0 rounded-xl border border-[#9bb89e] bg-white px-4 py-2.5 text-sm font-semibold text-[#1d4936] transition-colors hover:bg-[#e7f2e3]"
              >
                复制
              </button>
              <button
                id="dismiss-api-key"
                type="button"
                phx-click="dismiss_key"
                class="shrink-0 rounded-xl bg-[#1d4936] px-4 py-2.5 text-sm font-semibold text-white transition-colors hover:bg-[#2f6048]"
              >
                我已保存
              </button>
            </div>
            <p class="mt-2 text-xs leading-5 text-[#5f7d64]">
              离开或刷新页面后无法再次查看。丢失后只能删除并重新创建。
            </p>
            <script :type={Phoenix.LiveView.ColocatedHook} name=".CopyKey">
              export default {
                mounted() {
                  this.el.addEventListener("click", () => {
                    const value = this.el.dataset.value || ""
                    if (navigator.clipboard) navigator.clipboard.writeText(value)
                  })
                }
              }
            </script>
          </section>

          <div class="mt-5 grid gap-5 lg:grid-cols-[minmax(0,1fr)_18rem]">
            <div id="api-keys" phx-update="stream" class="space-y-2.5">
              <div
                id="empty-api-keys"
                class="hidden rounded-2xl border border-dashed border-[#d6dfd5] bg-white/60 px-6 py-10 text-center only:block"
              >
                <.icon name="hero-key" class="mx-auto size-8 text-[#9bb49f]" />
                <p class="mt-3 text-sm font-semibold text-[#415348]">还没有 API Key</p>
                <p class="mt-1 text-sm text-[#8a988d]">
                  在右侧创建一个，用于从外部程序调用 Authx API。
                </p>
              </div>

              <article
                :for={{dom_id, api_key} <- @streams.api_keys}
                id={dom_id}
                class="rounded-2xl border border-[#e1e8de] bg-white px-5 py-4"
              >
                <div class="flex flex-wrap items-start justify-between gap-3">
                  <div class="min-w-0">
                    <div class="flex flex-wrap items-center gap-2">
                      <h2 class="truncate text-sm font-semibold text-[#18271f]">{api_key.name}</h2>
                      <span class={status_class(api_key)}>{status_label(api_key)}</span>
                    </div>
                    <p class="mt-1.5 text-[11px] text-[#8a988d]">
                      创建 {format_datetime(api_key.inserted_at)} · 过期 {format_datetime(
                        api_key.expires_at
                      )}
                    </p>
                    <p class="text-[11px] text-[#8a988d]">最后使用 {format_last_used(api_key)}</p>
                  </div>
                  <div class="flex shrink-0 items-center gap-2">
                    <button
                      id={"delete-api-key-#{api_key.id}"}
                      type="button"
                      phx-click="select_delete"
                      phx-value-id={api_key.id}
                      class="rounded-full border border-[#e7c9c3] px-3.5 py-1.5 text-xs font-semibold text-[#8a3f33] transition-colors hover:bg-[#fdf3f1]"
                    >
                      删除
                    </button>
                  </div>
                </div>
              </article>
            </div>

            <aside>
              <div class="rounded-2xl border border-[#e1e8de] bg-white p-5">
                <p class="text-sm font-semibold text-[#18271f]">创建 API Key</p>
                <.form for={@form} id="api-key-form" phx-submit="create">
                  <.input
                    field={@form[:name]}
                    type="text"
                    label="名称"
                    placeholder="例如：CI deploy"
                    required
                    autocomplete="off"
                    class={@select_class}
                  />
                  <.input
                    field={@form[:expires_in]}
                    type="select"
                    label="有效期"
                    options={@expiry_options}
                    class={@select_class}
                  />
                  <button
                    id="create-api-key"
                    type="submit"
                    class="mt-5 w-full rounded-full bg-[#1d4936] px-5 py-2.5 text-sm font-semibold text-white transition-colors hover:bg-[#2f6048] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#3a7053]"
                  >
                    创建 API Key
                  </button>
                </.form>
                <p class="mt-3 text-[11px] leading-5 text-[#8a988d]">
                  完整 Key 只显示一次。API Key 不能创建或删除其他 API Key。
                </p>
              </div>
            </aside>
          </div>
        </div>
      </div>

      <div
        :if={@pending_delete}
        id="delete-api-key-dialog"
        class="fixed inset-0 z-50 flex items-end justify-center bg-[#18271f]/45 p-4 sm:items-center"
        role="dialog"
        aria-modal="true"
        aria-labelledby="delete-api-key-title"
      >
        <div class="w-full max-w-md rounded-2xl bg-white p-6 shadow-xl shadow-[#18271f]/20">
          <h2 id="delete-api-key-title" class="text-lg font-semibold text-[#18271f]">
            删除 API Key {@pending_delete.name}？
          </h2>
          <p class="mt-3 text-sm leading-6 text-[#68766b]">
            使用这个 Key 的请求会立即失败，删除后无法恢复。名称会被释放，可以重新创建同名 Key。
          </p>
          <div class="mt-6 flex flex-col-reverse gap-3 sm:flex-row sm:justify-end">
            <button
              id="delete-api-key-cancel"
              type="button"
              phx-click="cancel_delete"
              class="rounded-full border border-[#d6dfd5] px-4 py-2.5 text-sm font-semibold text-[#415348] transition-colors hover:bg-[#eff5ed]"
            >
              取消
            </button>
            <button
              id="delete-api-key-confirm"
              type="button"
              phx-click="delete"
              class="rounded-full bg-[#7a2f28] px-4 py-2.5 text-sm font-semibold text-white transition-colors hover:bg-[#8f3a31]"
            >
              删除
            </button>
          </div>
        </div>
      </div>
    </Layouts.app>
    """
  end

  defp assign_form(socket, params, error \\ nil) do
    assign(
      socket,
      :form,
      to_form(
        %{"name" => params["name"] || "", "expires_in" => params["expires_in"] || "90"},
        as: :api_key,
        errors: field_errors(error)
      )
    )
  end

  defp field_errors(nil), do: []

  defp field_errors(%Ash.Error.Invalid{errors: errors}) do
    Enum.flat_map(errors, fn
      %{field: :name, message: message} when is_binary(message) -> [name: {message, []}]
      _ -> []
    end)
  end

  defp field_errors(_error), do: []

  defp blank_params, do: %{"name" => "", "expires_in" => "90"}

  defp expires_in(params) do
    case Integer.parse(to_string(Map.get(params, "expires_in", "90"))) do
      {days, ""} when days in [30, 90, 365] -> days
      _ -> 90
    end
  end

  defp reload_stream(socket) do
    keys = ApiKeys.list_api_keys(socket.assigns.current_user)
    socket |> assign(:empty?, keys == []) |> stream(:api_keys, keys, reset: true)
  end

  defp status_label(%ApiKey{expires_at: %DateTime{} = expires_at}) do
    if DateTime.compare(expires_at, DateTime.utc_now()) == :gt, do: "有效", else: "已过期"
  end

  defp status_label(_api_key), do: "有效"

  defp status_class(%ApiKey{expires_at: %DateTime{} = expires_at}) do
    if DateTime.compare(expires_at, DateTime.utc_now()) == :gt do
      "shrink-0 rounded-full bg-[#e7f2e3] px-2.5 py-0.5 text-[11px] font-semibold text-[#3f6b48]"
    else
      "shrink-0 rounded-full bg-[#fbf1df] px-2.5 py-0.5 text-[11px] font-semibold text-[#8a6a2f]"
    end
  end

  defp status_class(_api_key),
    do:
      "shrink-0 rounded-full bg-[#e7f2e3] px-2.5 py-0.5 text-[11px] font-semibold text-[#3f6b48]"

  defp format_datetime(%DateTime{} = datetime) do
    Calendar.strftime(datetime, "%Y-%m-%d %H:%M") <> " UTC"
  end

  defp format_datetime(_), do: "未知"

  defp format_last_used(%ApiKey{last_used_at: %DateTime{} = last_used_at}),
    do: format_datetime(last_used_at)

  defp format_last_used(_api_key), do: "从未使用"

  defp error_message(%Ash.Error.Invalid{errors: errors}) do
    errors |> Enum.map(&Exception.message/1) |> Enum.join("；")
  end

  defp error_message(error), do: Exception.message(error)
end

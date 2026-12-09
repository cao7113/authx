defmodule AuthxWeb.Developer.ClientLive do
  @moduledoc """
  Shows and edits one client owned by the signed-in developer.
  """

  use AuthxWeb, :live_view

  alias Authx.Oauth.Clients
  alias Authx.Oauth.Resources.Client
  alias AuthxWeb.Developer.ClientForm

  @impl true
  def mount(%{"id" => client_id}, _session, socket) do
    case Clients.fetch_by_id(socket.assigns.current_user, client_id) do
      {:ok, client} ->
        {:ok,
         socket
         |> assign(:page_title, client.client_name || "客户端")
         |> assign(:client, client)
         |> assign(:confirming_disable, false)
         |> assign(ClientForm.build(ClientForm.params_for(client)))}

      {:error, :not_found} ->
        {:ok,
         socket
         |> put_flash(:error, "客户端不存在，或不属于你。")
         |> push_navigate(to: ~p"/developer/clients")}

      {:error, _error} ->
        {:ok,
         socket
         |> put_flash(:error, "无法读取客户端，请稍后再试。")
         |> push_navigate(to: ~p"/developer/clients")}
    end
  end

  @impl true
  def handle_event("save", %{"client" => params}, socket) do
    params = ClientForm.params_from_form(params)
    name = ClientForm.client_name(params)
    redirect_uris = ClientForm.redirect_uris(params)

    if name == "" or redirect_uris == [] do
      {:noreply,
       socket
       |> assign(ClientForm.build(params))
       |> assign(:error_messages, missing_field_messages(name, redirect_uris))
       |> put_flash(:error, "请填写客户端名称和至少一个回调地址。")}
    else
      attrs = %{
        client_name: name,
        redirect_uris: redirect_uris,
        scope: ClientForm.scope(params)
      }

      case Clients.update(socket.assigns.current_user, socket.assigns.client, attrs) do
        {:ok, updated} ->
          {:noreply,
           socket
           |> assign(:client, updated)
           |> assign(:page_title, updated.client_name || "客户端")
           |> assign(ClientForm.build(ClientForm.params_for(updated)))
           |> assign(:confirming_disable, false)
           |> put_flash(:info, "客户端已保存。")}

        {:error, error} ->
          {:noreply,
           socket
           |> assign(ClientForm.build(params, error))
           |> put_flash(:error, "保存失败，请检查表单。")}
      end
    end
  end

  @impl true
  def handle_event("confirm_disable", _params, socket) do
    {:noreply, assign(socket, :confirming_disable, true)}
  end

  def handle_event("cancel_disable", _params, socket) do
    {:noreply, assign(socket, :confirming_disable, false)}
  end

  def handle_event("disable", _params, socket) do
    case Clients.disable(socket.assigns.current_user, socket.assigns.client) do
      {:ok, updated} ->
        {:noreply,
         socket
         |> assign(:client, updated)
         |> assign(:confirming_disable, false)
         |> put_flash(:info, "客户端已停用，新的授权与令牌请求会被拒绝。")}

      {:error, _error} ->
        {:noreply,
         socket
         |> assign(:confirming_disable, false)
         |> put_flash(:error, "停用失败，请稍后再试。")}
    end
  end

  def handle_event("enable", _params, socket) do
    case Clients.enable(socket.assigns.current_user, socket.assigns.client) do
      {:ok, updated} ->
        {:noreply,
         socket
         |> assign(:client, updated)
         |> put_flash(:info, "客户端已重新启用。")}

      {:error, _error} ->
        {:noreply, put_flash(socket, :error, "启用失败，请稍后再试。")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div
        id="developer-client-page"
        class="min-h-[calc(100vh-4.5rem)] bg-[#fafbf8] px-5 py-8 sm:px-8 lg:px-12"
      >
        <div class="mx-auto max-w-5xl">
          <header>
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
            <div class="mt-2 flex flex-wrap items-center gap-3">
              <h1 class="text-3xl font-semibold tracking-[-0.04em] text-[#18271f]">
                {display_name(@client)}
              </h1>
              <span
                :if={@client.disabled_at}
                id="client-status-disabled"
                class="rounded-full bg-[#fdf3f1] px-3 py-1 text-xs font-semibold text-[#8a3f33]"
              >
                已停用
              </span>
              <span
                :if={is_nil(@client.disabled_at)}
                id="client-status-active"
                class="rounded-full bg-[#eff5ed] px-3 py-1 text-xs font-semibold text-[#415348]"
              >
                使用中
              </span>
            </div>
            <p class="mt-2 text-sm leading-6 text-[#68766b]">
              修改会立即影响后续的授权请求。已签发的令牌不受影响。
            </p>
          </header>

          <div
            :if={@error_messages != []}
            id="form-errors"
            class="mt-5 rounded-2xl border border-[#e7c9c3] bg-[#fdf3f1] px-5 py-3.5 text-sm text-[#8a3f33]"
          >
            <p :for={message <- @error_messages} class="flex gap-2">
              <.icon name="hero-exclamation-circle" class="mt-0.5 size-4 shrink-0" />
              <span>{message}</span>
            </p>
          </div>

          <div class="mt-5 grid gap-5 lg:grid-cols-[minmax(0,1fr)_18rem]">
            <div class="space-y-5">
              <div class="rounded-2xl border border-[#e1e8de] bg-white p-5 sm:p-6">
                <p class="text-[11px] font-semibold tracking-[0.08em] text-[#8a988d] uppercase">
                  Client ID
                </p>
                <code
                  id="client-id"
                  class="mt-2 block overflow-x-auto rounded-xl bg-[#f4f8f2] px-4 py-3 font-mono text-sm break-all text-[#1d4936]"
                >
                  {@client.id}
                </code>
                <p class="mt-2 text-xs leading-5 text-[#8a988d]">
                  公开标识，不是密钥，可以放在浏览器或客户端配置中。Authx 不签发 client secret。
                </p>
              </div>

              <div class="rounded-2xl border border-[#e1e8de] bg-white p-5 sm:p-6">
                <.form for={@form} id="client-form" phx-submit="save">
                  <.input
                    field={@form[:client_name]}
                    type="text"
                    label="客户端名称"
                    required
                    autocomplete="off"
                    class={ClientForm.input_class()}
                  />

                  <.input
                    field={@form[:redirect_uris]}
                    type="textarea"
                    label="回调地址（每行一个）"
                    rows="4"
                    required
                    class={ClientForm.input_class() <> " font-mono text-xs"}
                  />

                  <fieldset class="mt-4">
                    <legend class="text-sm font-semibold text-[#415348]">scope</legend>
                    <p class="mt-1 text-xs leading-5 text-[#8a988d]">
                      openid 始终包含。email 让应用读取你的邮箱，profile 让应用读取基础资料。
                    </p>
                    <div class="mt-2 flex flex-wrap items-center gap-x-5 gap-y-2">
                      <label class="flex items-center gap-2 text-sm text-[#415348]">
                        <input
                          type="checkbox"
                          checked
                          disabled
                          class="size-4 rounded border-[#d6dfd5] text-[#1d4936]"
                        /> openid
                      </label>
                      <.input
                        :for={scope <- ClientForm.optional_scopes()}
                        field={@form[ClientForm.scope_field(scope)]}
                        type="checkbox"
                        label={ClientForm.scope_label(scope)}
                        class="size-4 rounded border-[#d6dfd5] text-[#1d4936]"
                      />
                    </div>
                  </fieldset>

                  <div class="flex flex-col-reverse gap-3 pt-4 sm:flex-row sm:justify-end">
                    <.link
                      navigate={~p"/developer/clients"}
                      id="cancel-edit-client"
                      class="rounded-full border border-[#d6dfd5] px-4 py-2.5 text-center text-sm font-semibold text-[#415348] transition-colors hover:bg-[#eff5ed]"
                    >
                      取消
                    </.link>
                    <button
                      id="save-client"
                      type="submit"
                      class="rounded-full bg-[#1d4936] px-5 py-2.5 text-sm font-semibold text-white transition-colors hover:bg-[#2f6048] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#3a7053]"
                    >
                      保存修改
                    </button>
                  </div>
                </.form>
              </div>

              <div class="rounded-2xl border border-[#e1e8de] bg-white p-5 sm:p-6">
                <p class="text-sm font-semibold text-[#18271f]">生命周期</p>
                <p class="mt-2 text-xs leading-5 text-[#68766b]">
                  <%= if @client.disabled_at do %>
                    该客户端已停用。新的授权与令牌请求会被拒绝，已签发的令牌在过期前仍有效；重新启用后立即恢复。
                  <% else %>
                    停用后，新的授权与令牌请求会被拒绝，已签发的令牌在过期前仍有效；记录与用户授权都会保留，随时可以重新启用。
                  <% end %>
                </p>
                <div class="mt-4 flex flex-wrap gap-3">
                  <button
                    :if={@client.disabled_at}
                    id="enable-client"
                    type="button"
                    phx-click="enable"
                    class="rounded-full bg-[#1d4936] px-5 py-2.5 text-sm font-semibold text-white transition-colors hover:bg-[#2f6048] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#3a7053]"
                  >
                    重新启用
                  </button>
                  <button
                    :if={is_nil(@client.disabled_at)}
                    id="disable-client"
                    type="button"
                    phx-click="confirm_disable"
                    class="rounded-full border border-[#e7c9c3] px-5 py-2.5 text-sm font-semibold text-[#8a3f33] transition-colors hover:bg-[#fdf3f1] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#8a3f33]"
                  >
                    停用客户端
                  </button>
                </div>
              </div>
            </div>

            <aside>
              <div class="rounded-2xl border border-[#e1e8de] bg-white p-4">
                <p class="text-sm font-semibold text-[#18271f]">只读信息</p>
                <dl class="mt-2 divide-y divide-[#eef2ec] text-xs">
                  <div class="flex items-start justify-between gap-3 py-2.5">
                    <dt class="shrink-0 text-[#8a988d]">授权方式</dt>
                    <dd class="text-right font-mono text-[#415348] break-all">
                      {Enum.join(@client.grant_types || [], ", ")}
                    </dd>
                  </div>
                  <div class="flex items-start justify-between gap-3 py-2.5">
                    <dt class="shrink-0 text-[#8a988d]">响应类型</dt>
                    <dd class="text-right font-mono text-[#415348] break-all">
                      {Enum.join(@client.response_types || [], ", ")}
                    </dd>
                  </div>
                  <div class="flex items-start justify-between gap-3 py-2.5">
                    <dt class="shrink-0 text-[#8a988d]">认证方式</dt>
                    <dd class="text-right font-mono text-[#415348] break-all">
                      {@client.token_endpoint_auth_method || "未设置"}
                    </dd>
                  </div>
                  <div class="flex items-start justify-between gap-3 py-2.5">
                    <dt class="shrink-0 text-[#8a988d]">scope</dt>
                    <dd class="text-right font-mono text-[#415348] break-all">
                      {@client.scope || "未设置"}
                    </dd>
                  </div>
                  <div class="flex items-start justify-between gap-3 py-2.5">
                    <dt class="shrink-0 text-[#8a988d]">创建时间</dt>
                    <dd class="text-right text-[#415348]">{format_datetime(@client.inserted_at)}</dd>
                  </div>
                  <div class="flex items-start justify-between gap-3 py-2.5">
                    <dt class="shrink-0 text-[#8a988d]">最后更新</dt>
                    <dd class="text-right text-[#415348]">{format_datetime(@client.updated_at)}</dd>
                  </div>
                </dl>
              </div>
            </aside>
          </div>
        </div>
      </div>

      <div
        :if={@confirming_disable}
        id="disable-dialog"
        class="fixed inset-0 z-50 flex items-end justify-center bg-[#18271f]/45 p-4 sm:items-center"
        role="dialog"
        aria-modal="true"
        aria-labelledby="disable-dialog-title"
      >
        <div class="w-full max-w-md rounded-2xl bg-white p-6 shadow-xl shadow-[#18271f]/20">
          <h2 id="disable-dialog-title" class="text-lg font-semibold text-[#18271f]">
            停用 {display_name(@client)}？
          </h2>
          <p class="mt-3 text-sm leading-6 text-[#68766b]">
            停用后，该客户端无法发起新的授权或换取令牌。用户已有的授权记录与已签发的令牌不受影响。
          </p>
          <div class="mt-6 flex flex-col-reverse gap-3 sm:flex-row sm:justify-end">
            <button
              id="disable-cancel"
              type="button"
              phx-click="cancel_disable"
              class="rounded-full border border-[#d6dfd5] px-4 py-2.5 text-sm font-semibold text-[#415348] transition-colors hover:bg-[#eff5ed] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#3a7053]"
            >
              取消
            </button>
            <button
              id="disable-confirm"
              type="button"
              phx-click="disable"
              class="rounded-full bg-[#8a3f33] px-4 py-2.5 text-sm font-semibold text-white transition-colors hover:bg-[#75352b] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#8a3f33]"
            >
              停用客户端
            </button>
          </div>
        </div>
      </div>
    </Layouts.app>
    """
  end

  defp display_name(%Client{client_name: name}) when is_binary(name) and name != "", do: name
  defp display_name(_client), do: "未命名客户端"

  defp format_datetime(%DateTime{} = datetime) do
    Calendar.strftime(datetime, "%Y-%m-%d %H:%M") <> " UTC"
  end

  defp format_datetime(_), do: "未知"

  defp missing_field_messages(name, redirect_uris) do
    []
    |> then(fn messages ->
      if name == "", do: messages ++ ["客户端名称不能为空"], else: messages
    end)
    |> then(fn messages ->
      if redirect_uris == [], do: messages ++ ["至少填写一个回调地址"], else: messages
    end)
  end
end

defmodule AuthxWeb.Developer.ClientNewLive do
  @moduledoc """
  Registers a new OAuth/OIDC client for the signed-in developer.
  """

  use AuthxWeb, :live_view

  alias Authx.Oauth.Clients
  alias AuthxWeb.Developer.ClientForm

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "注册客户端")
     |> assign(ClientForm.build(ClientForm.blank_params()))}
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
      attrs =
        Clients.default_attrs(name, redirect_uris)
        |> Map.put(:scope, ClientForm.scope(params))

      case Clients.register(socket.assigns.current_user, attrs) do
        {:ok, client} ->
          {:noreply,
           socket
           |> put_flash(:info, "客户端已创建，请保存 client_id。")
           |> push_navigate(to: ~p"/developer/clients/#{client.id}")}

        {:error, error} ->
          {:noreply,
           socket
           |> assign(ClientForm.build(params, error))
           |> put_flash(:error, "客户端创建失败，请检查表单。")}
      end
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div
        id="developer-client-new-page"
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
            <h1 class="mt-2 text-3xl font-semibold tracking-[-0.04em] text-[#18271f]">
              注册客户端
            </h1>
            <p class="mt-2 text-sm leading-6 text-[#68766b]">
              注册后立即生效。客户端是公开应用，`client_id` 不是密钥。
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
            <div class="rounded-2xl border border-[#e1e8de] bg-white p-5 sm:p-6">
              <.form for={@form} id="client-form" phx-submit="save">
                <.input
                  field={@form[:client_name]}
                  type="text"
                  label="客户端名称"
                  placeholder="例如：My App"
                  required
                  autocomplete="off"
                  class={ClientForm.input_class()}
                />

                <.input
                  field={@form[:redirect_uris]}
                  type="textarea"
                  label="回调地址（每行一个）"
                  placeholder="https://app.example.com/auth/callback"
                  rows="4"
                  required
                  class={ClientForm.input_class() <> " font-mono text-xs"}
                />
                <p class="text-xs leading-5 text-[#8a988d]">
                  必须是带 host 的 HTTPS 地址，或 localhost / 127.0.0.1 / ::1 的 HTTP
                  地址；不允许 fragment。
                </p>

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
                    id="cancel-new-client"
                    class="rounded-full border border-[#d6dfd5] px-4 py-2.5 text-center text-sm font-semibold text-[#415348] transition-colors hover:bg-[#eff5ed]"
                  >
                    取消
                  </.link>
                  <button
                    id="save-client"
                    type="submit"
                    class="rounded-full bg-[#1d4936] px-5 py-2.5 text-sm font-semibold text-white transition-colors hover:bg-[#2f6048] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#3a7053]"
                  >
                    创建客户端
                  </button>
                </div>
              </.form>
            </div>

            <aside class="space-y-4">
              <div class="rounded-2xl border border-[#e1e8de] bg-white p-5">
                <p class="text-sm font-semibold text-[#18271f]">本版本固定配置</p>
                <dl class="mt-3 space-y-2.5 text-xs">
                  <div class="flex items-center justify-between gap-3">
                    <dt class="text-[#8a988d]">授权方式</dt>
                    <dd class="font-mono text-[#415348]">authorization_code</dd>
                  </div>
                  <div class="flex items-center justify-between gap-3">
                    <dt class="text-[#8a988d]">响应类型</dt>
                    <dd class="font-mono text-[#415348]">code</dd>
                  </div>
                  <div class="flex items-center justify-between gap-3">
                    <dt class="text-[#8a988d]">认证方式</dt>
                    <dd class="font-mono text-[#415348]">none</dd>
                  </div>
                  <div class="flex items-center justify-between gap-3">
                    <dt class="text-[#8a988d]">scope</dt>
                    <dd class="text-right text-[#415348]">openid 起，可勾选</dd>
                  </div>
                </dl>
              </div>

              <div class="rounded-2xl border border-[#e1e8de] bg-[#f7faf5] p-5 text-xs leading-5 text-[#68766b]">
                <.icon name="hero-information-circle" class="size-4 text-[#659776]" />
                创建后你会得到 `client_id`。它用于标识应用，可以公开；Authx 当前不签发
                client secret。
              </div>
            </aside>
          </div>
        </div>
      </div>
    </Layouts.app>
    """
  end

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

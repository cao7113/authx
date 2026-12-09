defmodule AuthxWeb.Developer.ClientsLive do
  @moduledoc """
  Lists the clients owned by the signed-in developer.
  """

  use AuthxWeb, :live_view

  alias Authx.Oauth.Clients
  alias Authx.Oauth.Resources.Client

  @impl true
  def mount(_params, _session, socket) do
    clients = Clients.list(socket.assigns.current_user)

    {:ok,
     socket
     |> assign(:page_title, "我的客户端")
     |> assign(:empty?, clients == [])
     |> stream(:clients, clients)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div
        id="developer-clients-page"
        class="min-h-[calc(100vh-4.5rem)] bg-[#fafbf8] px-5 py-8 sm:px-8 lg:px-12"
      >
        <div class="mx-auto max-w-5xl">
          <header class="flex flex-wrap items-end justify-between gap-4">
            <div class="max-w-xl">
              <p class="text-xs font-semibold tracking-[0.14em] text-[#659776] uppercase">
                开发者控制台
              </p>
              <h1 class="mt-2 text-3xl font-semibold tracking-[-0.04em] text-[#18271f]">
                我的客户端
              </h1>
              <p class="mt-2 text-sm leading-6 text-[#68766b]">
                管理你接入 Authx 的应用。客户端只属于你，其他开发者不可见、不可修改。
              </p>
            </div>
            <div class="flex flex-wrap items-center gap-2">
              <.link
                navigate={~p"/developer/api-keys"}
                id="api-keys-link"
                class="inline-flex items-center gap-2 rounded-full border border-[#d6dfd5] px-4 py-2.5 text-sm font-semibold text-[#415348] transition-colors hover:border-[#b9cbb6] hover:bg-[#eff5ed]"
              >
                <.icon name="hero-key" class="size-4" /> API Keys
              </.link>
              <.link
                navigate={~p"/developer/clients/new"}
                id="new-client-link"
                class="inline-flex items-center gap-2 rounded-full bg-[#1d4936] px-4 py-2.5 text-sm font-semibold text-white transition-colors hover:bg-[#2f6048] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#3a7053]"
              >
                <.icon name="hero-plus" class="size-4" /> 注册客户端
              </.link>
            </div>
          </header>

          <div id="clients" phx-update="stream" class="mt-6 space-y-2.5">
            <div
              id="empty-clients"
              class="hidden rounded-2xl border border-dashed border-[#d6dfd5] bg-white/60 px-6 py-10 text-center only:block"
            >
              <.icon name="hero-cube" class="mx-auto size-8 text-[#9bb49f]" />
              <p class="mt-3 text-sm font-semibold text-[#415348]">还没有客户端</p>
              <p class="mt-1 text-sm text-[#8a988d]">
                注册第一个客户端后，就可以开始接入 Authx。
              </p>
            </div>

            <.link
              :for={{dom_id, client} <- @streams.clients}
              id={dom_id}
              navigate={~p"/developer/clients/#{client.id}"}
              aria-label={"管理客户端 #{display_name(client)}"}
              class="group flex flex-wrap items-center justify-between gap-x-5 gap-y-3 rounded-2xl border border-[#e1e8de] bg-white px-5 py-4 shadow-[0_12px_40px_-32px_rgba(29,73,54,0.35)] transition-colors hover:border-[#bfd2bb] hover:bg-[#fcfdfb] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#3a7053]"
            >
              <div class="min-w-0 flex-1">
                <div class="flex flex-wrap items-center gap-2">
                  <h2 class="truncate text-base font-semibold text-[#18271f] transition-colors group-hover:text-[#2f6048]">
                    {display_name(client)}
                  </h2>
                  <span class="shrink-0 rounded-full bg-[#eff5ed] px-2.5 py-0.5 text-[11px] font-semibold text-[#415348]">
                    {client.scope || "未设置 scope"}
                  </span>
                  <span
                    :if={client.disabled_at}
                    class="shrink-0 rounded-full bg-[#fdf3f1] px-2.5 py-0.5 text-[11px] font-semibold text-[#8a3f33]"
                  >
                    已停用
                  </span>
                </div>
                <p class="mt-1 truncate font-mono text-[11px] text-[#8a988d]">{client.id}</p>
                <p class="mt-0.5 flex min-w-0 items-center gap-1.5 truncate text-[11px] text-[#a0aea2]">
                  <.icon name="hero-arrow-uturn-right" class="size-3 shrink-0" />
                  <span class="truncate font-mono">{first_redirect_uri(client)}</span>
                  <span :if={length(client.redirect_uris) > 1} class="shrink-0">
                    · 另有 {length(client.redirect_uris) - 1} 个
                  </span>
                </p>
              </div>

              <div class="flex shrink-0 items-center gap-4">
                <span class="hidden text-xs text-[#8a988d] sm:inline">
                  {length(client.redirect_uris)} 个回调 · {format_datetime(client.updated_at)}
                </span>
                <span class="inline-flex items-center gap-1 rounded-full border border-[#d6dfd5] px-3 py-1.5 text-xs font-semibold text-[#415348] transition-colors group-hover:border-[#1d4936] group-hover:bg-[#1d4936] group-hover:text-white">
                  管理客户端
                  <.icon
                    name="hero-arrow-right"
                    class="size-3.5 transition-transform group-hover:translate-x-0.5"
                  />
                </span>
              </div>
            </.link>
          </div>
        </div>
      </div>
    </Layouts.app>
    """
  end

  defp display_name(%Client{client_name: name}) when is_binary(name) and name != "", do: name
  defp display_name(_client), do: "未命名客户端"

  defp first_redirect_uri(%Client{redirect_uris: [uri | _]}) when is_binary(uri), do: uri
  defp first_redirect_uri(_client), do: "未设置回调地址"

  defp format_datetime(%DateTime{} = datetime) do
    Calendar.strftime(datetime, "%Y-%m-%d %H:%M") <> " UTC"
  end

  defp format_datetime(_), do: "未知"
end

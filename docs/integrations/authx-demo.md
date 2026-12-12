# Authx Demo

> 状态：**已审核并实施**。实现与本文档一致；后续变更请同步更新本文件。

`demo/` 是仓库内独立的 Phoenix 应用（OTP app `:authx_demo`），作为 Authx 的
OIDC 公开客户端示例。它使用 Authorization Code + S256 PKCE，拥有自己的 Mix
项目、`mix.lock`、依赖、构建目录、PostgreSQL 数据库和 HTTP 端口，不依赖或
读取 Authx 的应用数据。

本文覆盖：本地运行、登录设计、实现要点、Ash 依赖分工、Admin 后台、验收、
安全限制与回滚。OIDC 协议本身的流程见
[OIDC 客户端登录流程](oidc-client-flow.md)。

## 1. 目标与范围

让 `demo/` 以 OIDC 客户端身份接入 Authx：

- 使用 Authorization Code + S256 PKCE。
- 公开客户端（`token_endpoint_auth_method=none`），不保存 client secret。
- 验证 ID Token 的签名、issuer、audience、时效与 nonce。
- 按 Authx 的 `sub` 关联本地用户，登录后在 demo 首页显示身份并支持退出
  demo 会话。

不做的事：

- 不实现 refresh token、全局注销、动态客户端注册。
- 不把 demo 的会话或数据库与 Authx 合并。
- demo 只接入 Authx 一个 issuer，使用 AshAuthentication 标准的 UserIdentity
  资源保存 `sub`。

## 2. 本地运行

需要 Elixir/OTP、PostgreSQL 和可运行的 Authx 开发服务。

先在仓库根目录准备并启动 Authx：

```sh
mix dev.setup
mix phx.server
```

另开终端，从 demo 项目目录安装它自己的依赖、创建独立数据库并启动：

```sh
cd demo
mix setup
mix ecto.setup
AUTHX_CLIENT_ID=00000000-0000-7000-8000-000000000001 mix phx.server
```

浏览器访问 <http://localhost:4001>，点击「使用 Authx 登录」。Authx 默认在
<http://localhost:4000>；客户端数据库名为 `authx_demo_dev`。运行 `mix setup`
或 `mix test` 时，Mix 会使用 `demo/` 自己的 `deps/` 和 `_build/`。

可通过 `AUTHX_CLIENT_ID`、`AUTHX_ISSUER_URL`、`AUTHX_REDIRECT_URI` 覆盖客户端
配置；回调必须和 Authx 中注册的地址一致。Authx 侧默认回调为
`http://localhost:4001/auth/user/authx/callback`，可用
`AUTHX_DEMO_CALLBACK` 覆盖。

## 3. 身份关联设计

demo 将 Authx 的 `sub` 存入 AshAuthentication 的 UserIdentity 资源，并用
`(strategy, sub)` 关联本地用户；email 是可更新属性，不作为账号合并键。
这符合 demo 当前 AshAuthentication 版本的资源模型，也保留了之后接入其他
issuer 的扩展空间。

## 4. 总体流程

```text
浏览器 localhost:4001
   │  GET /auth/user/authx
   ▼
Demo (AshAuthentication OIDC strategy)
   │  读 discovery，生成 state/nonce/PKCE，302
   ▼
Authx localhost:4000 /oidc/authorize
   │  用户登录 + consent
   ▼
Demo /auth/user/authx/callback   ← code + state
   │  服务端 POST /oidc/token（client_id + code_verifier）
   ▼
验证 ID Token → 按 (strategy, sub) 查 UserIdentity
   │  无身份记录时按 verified email 匹配/创建本地用户
   ▼
写 UserIdentity + demo session → 重定向 /
```

## 5. 端口与客户端注册

Authx 开发服务器固定占用 `4000`（issuer `http://localhost:4000`）；demo 默认
监听 `4001`，LiveDebugger 使用 `4041`：

- demo 本地默认端口为 **4001**（测试配置也使用 4001，但测试不启动服务器）。
- demo 的 LiveDebugger 开发端口为 **4008**；Authx 本地开发默认占用 4007，
  两个应用同时运行时不会冲突。
- demo 回调基址：`http://localhost:4001/auth`。
- 实际回调：`http://localhost:4001/auth/user/authx/callback`。
- 为 demo 注册独立的 Authx 客户端：

| 字段 | 值 |
|---|---|
| client_id | `00000000-0000-7000-8000-000000000001` |
| client_name | `Authx Demo local OIDC client` |
| redirect_uri | `http://localhost:4001/auth/user/authx/callback` |
| scope | `openid email` |
| token_endpoint_auth_method | `none` |
| grant_types / response_types | `authorization_code` / `code` |

`Client.register` 要求 actor 为 developer，因此由 `mix dev.developer` 以开发
管理员（同时是 developer）身份注册。同一 developer 可以拥有多个客户端。

## 6. 实现说明

### 6.1 Authx 仓库（客户端注册）

在 `config/dev.exs` 的 `:client_apps` 列表中配置 demo 客户端：

```elixir
%{
  client_id: "00000000-0000-7000-8000-000000000001",
  client_name: "Authx Demo OIDC client",
  redirect_uri: "http://localhost:4001/auth/user/authx/callback"
}
```

`mix dev.setup` 会调用 `mix dev.developer`；已有数据库时可单独运行它。任务会为
开发管理员准备 developer 身份，并按 `:client_apps` 配置确保客户端已注册且
回调一致，输出中包含 demo 客户端 ID。设置 `AUTHX_DEMO_CALLBACK` 可覆写默认
回调地址。

### 6.2 demo 配置与密钥

`config/runtime.exs`：

```elixir
# demo 本地默认端口 4001，避免与 Authx(4000) 冲突
config :authx_demo, AuthxDemoWeb.Endpoint,
  http: [
    port:
      String.to_integer(
        System.get_env("PORT", if(config_env() == :dev, do: "4001", else: "4000"))
      )
  ]

config :authx_demo,
  oidc_client_id:
    System.get_env("AUTHX_CLIENT_ID", "00000000-0000-7000-8000-000000000001"),
  oidc_issuer: System.get_env("AUTHX_ISSUER_URL", "http://localhost:4000"),
  oidc_redirect_uri: System.get_env("AUTHX_REDIRECT_URI", "http://localhost:4001/auth")
```

生产环境应显式设置 `AUTHX_CLIENT_ID`、`AUTHX_ISSUER_URL` 和
`AUTHX_REDIRECT_URI`，不依赖 localhost 默认值。

`lib/authx_demo/secrets.ex` 把 OIDC 策略需要的密钥映射到上面的配置：

```elixir
def secret_for(
      [:authentication, :strategies, :authx, key],
      AuthxDemo.Accounts.User,
      _opts,
      _context
    )
    when key in [:client_id, :base_url, :redirect_uri] do
  config_key =
    case key do
      :client_id -> :oidc_client_id
      :base_url -> :oidc_issuer
      :redirect_uri -> :oidc_redirect_uri
    end

  Application.fetch_env(:authx_demo, config_key)
end
```

### 6.3 用户与身份资源

`lib/authx_demo/accounts/user.ex`：

1. `attributes` 增加：

```elixir
attribute :email, :ci_string do
  allow_nil? false
  public? true
end
```

2. `identities` 增加：

```elixir
identity :unique_email, [:email]
```

3. `actions` 中删除当前未使用且引用不存在字段的 `read :get_by_subject`
   （它按 `subject` 过滤，但 User 没有该属性；OIDC 使用 `register_with_authx`
   注册流程，不依赖此 action）。

4. 新增注册 action。v4.15 的 `IdentityChange` 不会把 `user_info` 写进用户属性，
   因此还需要一个小 change 在它之前把 email 落到用户记录上：

```elixir
# lib/authx_demo/accounts/changes/set_email_from_user_info.ex
defmodule AuthxDemo.Accounts.Changes.SetEmailFromUserInfo do
  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, _context) do
    user_info = Ash.Changeset.get_argument(changeset, :user_info)
    Ash.Changeset.change_attribute(changeset, :email, user_info["email"])
  end
end
```

```elixir
create :register_with_authx do
  argument :user_info, :map, allow_nil?: false
  argument :oauth_tokens, :map, allow_nil?: false, sensitive?: true

  upsert? true
  upsert_identity :unique_email
  upsert_fields [:email]

  change AshAuthentication.GenerateTokenChange
  change AuthxDemo.Accounts.Changes.SetEmailFromUserInfo
  change AshAuthentication.Strategy.OAuth2.IdentityChange
end
```

5. `authentication.strategies` 增加：

```elixir
oidc :authx do
  client_id AuthxDemo.Secrets
  base_url AuthxDemo.Secrets
  redirect_uri AuthxDemo.Secrets
  identity_resource AuthxDemo.Accounts.UserIdentity

  client_authentication_method "none"
  code_verifier true
  nonce true
  trust_email_verified? true
  authorization_params scope: "email"
end
```

要点：

- `openid` 由 Assent 自动加入 scope；客户端白名单为 `openid email`。
- `trust_email_verified? true`：Authx 签发 `email_verified`，且注册 action 用
  `unique_email` 作为 upsert identity，满足框架“按已验证 email 关联已有账号”
  的安全条件。
- 参数 `oauth_tokens` 必须 `sensitive?: true`，否则触发编译警告。
- 同一账号已有另一个 Authx `sub` 时，框架会拒绝自动关联，符合预期。

`lib/authx_demo/accounts/user_identity.ex`：

```elixir
defmodule AuthxDemo.Accounts.UserIdentity do
  use Ash.Resource,
    otp_app: :authx_demo,
    domain: AuthxDemo.Accounts,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshAuthentication.UserIdentity]

  user_identity do
    user_resource AuthxDemo.Accounts.User
  end

  postgres do
    table "user_identities"
    repo AuthxDemo.Repo
  end
end
```

并在 `AuthxDemo.Accounts` 的 `resources` 中登记。

该扩展自动生成：

- `uid`（Authx `sub`）、`strategy`（`authx`）、`user_id`、access/refresh token 字段。
- `(uid, strategy)` 唯一身份。
- `upsert` / `read` / `destroy` action，以及与 User 的 belongs-to 关系。
- User 侧自动生成 `has_many :identities`（由 strategy 的 `identity_resource`
  触发，无需手写关系）。

### 6.4 数据库迁移

```sh
cd demo
mix ash.codegen add_authx_oidc_identity
mix ecto.migrate
```

预期迁移内容：

- `users.email`（`:citext`，非空）+ `users_unique_email_index` 唯一索引。
- `user_identities` 表：`id`、`user_id` FK、`uid`、`strategy`、token 字段、
  时间戳；`(uid, strategy)` 唯一索引。

注意：若 demo 开发库已有用户行，新增非空 `email` 会失败。本方案假定 demo
是本地试验库；如确有数据，执行前需先清空或人工回填。迁移文件生成后纳入
demo 仓库，不手写 SQL。

### 6.5 首页与路由

`lib/authx_demo_web/controllers/page_controller.ex`：

```elixir
def home(conn, _params) do
  render(conn, :home, current_user: conn.assigns[:current_user])
end
```

`home.html.heex` 为演示用的简洁页面（保留 `<Layouts.app flash={@flash}>`）：

- 未登录：说明文字 + `<a id="authx-sign-in" href="/auth/user/authx">使用 Authx 登录</a>`。
- 已登录：显示 `current_user.email`、本地用户 id，以及
  `<form action={~p"/sign-out"} method="delete">` 退出按钮。框架的
  `sign_out_route` 只生成 `DELETE /sign-out`（以及 GET 确认页），不能用 POST。
- 使用自定义 Tailwind 类做卡片式布局，不引入新依赖、不使用内联 `<script>`。

`auth_routes AuthController, AuthxDemo.Accounts.User, path: "/auth"` 已存在，
无需新增路由；OIDC 回调路径由框架生成：
`/auth/user/authx`、`/auth/user/authx/callback`。

### 6.6 测试

- `test/authx_demo_web/controllers/page_controller_test.exs`：
  - 未登录时 `#authx-sign-in` 的 `href` 为 `/auth/user/authx`。
- `test/authx_demo/accounts/authx_identity_test.exs`，直接调用
  `:register_with_authx`：
  - 同一 `sub` 重复注册得到同一本地用户；已关联后 provider 传来的新 email
    不会覆盖本地 email（框架的防篡改行为）。
  - 不同 `sub`、相同 email 时拒绝自动关联，用户仍只有一条本地记录。
  - 生成 UserIdentity 记录，`strategy == "authx"`，`uid == sub`。
- 不写依赖真实 Authx 网络的单元测试；完整 OIDC 往返在手工验收中覆盖。

## 7. Ash 依赖分工

说明每个 Ash 相关依赖在“作为 Authx 客户端”这一场景下的实际作用，以及哪些是
业务必需、哪些只是开发工具。

### 7.1 速览

| 库 | 层次 | 在本项目中的作用 | 业务必需 | 可直接删除 |
|---|---|---|---|---|
| `ash` | 核心 | 定义 User / Token / UserIdentity 资源、动作与策略 | 是 | 否 |
| `ash_postgres` | 数据层 | 资源落库、迁移、resource snapshot、Repo | 是 | 否 |
| `ash_authentication` | 认证核心 | OIDC 策略、ID Token 校验、token 签发、Plug 与会话 | 是 | 否 |
| `ash_authentication_phoenix` | 认证 Web 层 | 登录/登出/回调路由、默认登录 UI、LiveView 会话 | 是 | 否 |
| `ash_phoenix` | Phoenix 集成 | 仅 dev 下的 codegen 状态检查 | 否 | 仅可删显式声明（仍被传递依赖引入） |
| `ash_admin` | 管理后台 | 所有环境的 `/admin`，以登录 User 为 actor | 否 | 是（连同 `/admin` 路由） |

版本快照（`mix.lock`）：`ash 3.37.6`、`ash_postgres 2.16.0`、
`ash_phoenix 2.3.26`、`ash_authentication 4.15.1`、
`ash_authentication_phoenix 2.17.4`、`ash_admin 1.4.0`。

### 7.2 各库说明

**ash** — 框架核心：声明式资源（attribute / action / identity / policy）、
领域（domain）、扩展机制与授权。本身不关心 Web，也不关心认证。本项目中：

- `AuthxDemo.Accounts.User`、`Token`、`UserIdentity` 三个资源的声明。
- `AuthxDemo.Accounts` 领域（`config :authx_demo, ash_domains: [...]`）。
- `Ash.Policy.Authorizer` 与 `bypass AshAuthentication.Checks.AshAuthenticationInteraction`，
  让认证框架内部读写 token / 用户时绕过普通策略。
- `upsert? upsert_identity :unique_email`：OIDC 回调按 email upsert 本地用户。
- 与认证相关的扩展声明（`extensions: [AshAuthentication]` 等）都挂在这里。

**ash_postgres** — `ash` 的 PostgreSQL 数据层，提供 `AshPostgres.Repo`、迁移
生成与 resource snapshot。本项目中：

- `AuthxDemo.Repo` 基于 `AshPostgres.Repo`。
- `users`、`user_identities`、`tokens` 三张表对应 `priv/repo/migrations/`，
  schema 快照在 `priv/resource_snapshots/repo/`。
- 修改资源后需要用 Ash 的 codegen 任务更新迁移/快照（见 `ash_phoenix` 一节）。

**ash_authentication** — 认证核心库，不依赖 Phoenix：

- **策略**：本项目的 `oidc :authx` 策略——读取 discovery 文档、生成
  state / nonce / PKCE、用授权码换取 token、校验 ID Token 的
  issuer / audience / 时效 / nonce。
- **token 子系统**：`TokenResource` 扩展、`GenerateTokenChange`、签名密钥
  （`AuthxDemo.Secrets` 实现 `AshAuthentication.Secret`）。
- **身份关联**：`AshAuthentication.UserIdentity` 扩展，用 `(strategy, uid)`
  保存 Authx 的 `sub`，与本地用户一一对应。
- **Plug 与会话**：`load_from_session` / `load_from_bearer` /
  `store_in_session`，以及 `AshAuthentication.Supervisor`（在
  `AuthxDemo.Application` 中启动）。

一句话：**OIDC 的协议细节全部在这里**，没有它就没有真正的 OIDC 登录。

**ash_authentication_phoenix** — 上一节库的 Phoenix / LiveView 适配层，提供
“用户看得见”的部分：

- `AshAuthentication.Phoenix.Router` 提供的路由宏：`auth_routes`
  （`/auth/user/authx/callback` 等回调端点）、`sign_in_route`、`sign_out_route`、
  `reset_route`、`confirm_route`、`magic_sign_in_route`、
  `ash_authentication_live_session`。
- `AshAuthentication.Phoenix.Controller`：`AuthController` 的接入点与
  `store_in_session/2`。
- `AshAuthentication.Phoenix.LiveSession`：嵌套 LiveView 中恢复
  `current_user`。
- `AshAuthentication.Phoenix.Overrides` + 内置 `Components`：`/sign-in`
  页面的默认 UI（“使用 Authx 登录”按钮由 OIDC 策略自动生成）。

本项目的 `/sign-in` 是框架默认页面，只通过 `AuthxDemoWeb.AuthOverrides`
做样式覆盖。

**ash_phoenix** — Ash 的通用 Phoenix 集成（表单、LiveView 数据绑定、codegen
检查）。本项目**没有使用其表单/LiveView 能力**，唯一的直接引用是：

- `plug AshPhoenix.Plug.CheckCodegenStatus`（仅在 `code_reloading?` 即 dev
  下启用）：请求时检查是否有未生成的 Ash codegen，避免用过期 schema 调试。
- `.formatter.exs` 的 `import_deps`。

注意：`ash_authentication_phoenix` 与 `ash_admin` 都把它列为**非 optional**
依赖，所以即使删掉 `mix.exs` 中的显式声明，它依然会被下载和编译。删除显式
声明只会失去上面的 dev 检查，不会减少依赖树。

**ash_admin** — Ash 资源的通用管理后台，按 domain 自动生成增删改查界面。
细节见下文「Admin 后台」一节。

### 7.3 一次登录中谁做了什么

```text
浏览器访问 /sign-in
  └─ ash_authentication_phoenix 渲染默认登录页（含 Authx 按钮）

点击“使用 Authx 登录” → GET /auth/user/authx
  └─ ash_authentication 的 OIDC 策略：读 discovery、生成 state/nonce/PKCE、302 到 Authx

Authx 授权完成 → GET /auth/user/authx/callback
  └─ ash_authentication_phoenix 的 auth_routes 接收回调
  └─ ash_authentication 校验 ID Token、换 token
  └─ ash 执行 register_with_authx 动作：写 users / user_identities / tokens
     （ash_postgres 落库）

重定向回首页
  └─ AuthController.success/4（ash_authentication_phoenix）→ store_in_session
  └─ 后续请求 load_from_session（ash_authentication）恢复 current_user
  └─ LiveView 由 ash_authentication_live_session 注入当前用户
```

### 7.4 精简建议

- 想减小依赖树：移除 `ash_admin`（以及 `router.ex` 中的 `/admin` 作用域、
  `AshAdmin.Domain` 扩展）。`ash_phoenix` 仍会作为
  `ash_authentication_phoenix` 的传递依赖保留。
- 想移除 `ash_authentication_phoenix`：需要手写登录页、OAuth 回调控制器、
  会话读写与 LiveView 用户加载，相当于重做本项目最核心的部分，不建议。
- `ash`、`ash_postgres`、`ash_authentication` 是认证链路的必要组成，
  不可移除。

## 8. Admin 后台

AshAdmin 是查看 / 修改 users、user_identities、tokens 数据的调试入口，
与 OIDC 客户端功能无关。

### 8.1 入口与环境

- 顶部导航右上角的 **Admin** 链接（`components/layouts.ex`）指向 `/admin`。
- 路由在 `router.ex` 中**无条件挂载**，dev / test / prod 都可用：

  ```elixir
  pipeline :admin do
    plug :put_admin_actor
  end

  scope "/admin" do
    pipe_through [:browser, :admin]
    ash_admin "/", session: [{__MODULE__, :admin_session, []}]
  end
  ```

- 侧栏按 domain 自动列出资源；本项目只暴露 `AuthxDemo.Accounts` 下的
  `User`、`Token`、`UserIdentity`。

### 8.2 以当前登录 User 为 actor

AshAdmin 的 actor 不是由服务端直接读取的，链路是：

```text
浏览器 JS document.cookie
  → LiveView connect params（AshAdmin 的 liveSocket params()）
  → AshAdmin.ActorPlug.actor_assigns/2
  → 按 actor_resource / actor_domain / actor_primary_key 加载记录
```

因此服务端要做的只是：在渲染 `/admin` 的响应里写好这些 cookie。
`router.ex` 的 `:put_admin_actor` 在 `:browser` 之后运行，
`conn.assigns.current_user`（由 `load_from_session` 提供）存在时写入：

| cookie | 值 |
|---|---|
| `actor_resource` | `User` |
| `actor_domain` | `Accounts` |
| `actor_primary_key` | 当前用户 id |
| `actor_action` | `read` |
| `actor_authorizing` | 当前设为 `false`（绕过授权，侧栏显示 "Auth bypassed"）；设为 `true` 则按 policy 授权 |
| `actor_paused` | `false`，表示 actor 生效 |

未登录访问 `/admin` 时删除这些 cookie。

两个必须注意的点：

1. **cookie 必须是 `http_only: false`。**
   `Plug.Conn.put_resp_cookie/4` 的 `:http_only` 默认是 `true`，一旦写成
   HttpOnly，`document.cookie` 读不到，connect params 里就没有 actor，
   页面会显示 "No actor"，且没有任何报错。当前统一使用：

   ```elixir
   defp admin_cookie_opts, do: [path: "/", http_only: false, same_site: "Lax"]
   ```

2. **session 里必须有 `"actor_tenant"` 键。**
   `AshAdmin.ActorPlug` 的匹配要求该键存在，但 AshAdmin 的 cookie 复制列表
   里没有 `actor_tenant`。`router.ex` 通过 `ash_admin` 的 `:session` 选项注入：

   ```elixir
   ash_admin "/", session: [{__MODULE__, :admin_session, []}]

   def admin_session(_conn), do: %{"actor_tenant" => nil}
   ```

   没有它时，连接后的页面正常，但首屏（disconnected render）actor 为 nil。

首屏时序：

- **登录后第一次进入 `/admin`**：本次响应才写入 actor cookie，服务端渲染
  时还读不到，首屏侧栏可能短暂显示 "No actor"；WebSocket 连接后 JS 读到
  cookie 并作为 connect params 上报，actor 随即出现。
- **再次进入 `/admin`**：请求已带 cookie，首屏即显示 `User: <uuid>` 与
  "Auth enforced / Auth bypassed"。

### 8.3 资源侧配置

`lib/authx_demo/accounts/user.ex`：

```elixir
use Ash.Resource,
  ...
  extensions: [AshAuthentication, AshAdmin.Resource]

admin do
  actor? true
end
```

- 必须加入 `AshAdmin.Resource` 扩展，`admin` 段才可用。
- `actor? true` 让 User 出现在侧栏的 actor 候选列表中，并允许按 id 加载。

### 8.4 权限

演示项目为便于操作数据，`User` 与 `Token` 都保留了 AshAuthentication 的
bypass，并额外加了一条 allow-all policy：

```elixir
policy always() do
  authorize_if always()
end
```

当前项目把 `actor_authorizing` 设为 `false`，AshAdmin 以 `authorize?: false`
执行，直接绕过 policy（actor 仍会加载并显示）。即使改成 `true`，上面的
allow-all policy 也会让以 User 为 actor 的读写全部放行。

### 8.5 验证

```sh
# 看 Set-Cookie 是否可被 JS 读取（不应出现 HttpOnly）
curl -s -D - -o /dev/null -H "Cookie: _authx_demo_key=<session>" \
  http://localhost:4001/admin | grep -i "set-cookie: actor"
```

浏览器侧：

- DevTools → Application → Cookies，确认 `actor_*` 存在且 **HttpOnly = false**；
- 侧栏 Actor 区应显示 `User: <本地用户 id>`，状态点为绿色；
- 打开 `Users` 页面能列出数据，说明 actor 加载与数据访问正常
  （当前 `actor_authorizing=false`，请求不经过 policy）。

## 9. 验收

### 自动

```sh
# 根仓库
mix precommit

# demo
cd demo && mix precommit
```

### 手工端到端

1. 根仓库准备开发库与客户端：

   ```sh
   mix dev.setup   # 或已有库时 mix dev.developer
   ```

   确认输出包含 demo 客户端 ID `00000000-0000-7000-8000-000000000001`。

2. 启动 Authx：`mix phx.server`（<http://localhost:4000>）。

3. 启动 demo：

   ```sh
   cd demo
   mix phx.server                          # 默认 http://localhost:4001
   ```

4. 打开 `http://localhost:4001`，点击“使用 Authx 登录”：
   - 跳转 Authx，使用 `admin@l.h` / `password123456` 登录。
   - consent 页面批准 `openid email`。
   - 回到 demo，首页显示 Authx 账号的 email。
5. 退出 demo 后重新登录：
   - 不要求重新输入 Authx 凭据（Authx 会话仍有效时），仍得到同一个本地用户。
6. 在 Authx 侧撤销/删除该用户后再次登录，demo 应创建新的本地用户（旧身份成为
   孤立记录，可按需后续清理）。

## 10. 安全与限制

- demo 是公开客户端，只依赖 PKCE + state + nonce；不要在 demo 保存 Authx 密码或
  client secret。公开客户端的威胁模型、`client_id` 是否可被他人使用，以及
  后续增加 `client_secret_basic` / `private_key_jwt` / mTLS 的建议见
  [OAuth 2.1 / OIDC 架构与客户端管理](../oidc-client-management.md)。
- demo 的 `(uid, strategy)` 身份记录只对应一个 issuer；若未来接入第二个 issuer，
  需改为按 issuer 区分或使用独立用户身份资源。
- 本地默认 issuer 是 `http://localhost:4000`，生产必须使用 HTTPS 并显式配置
  `AUTHX_CLIENT_ID`、`AUTHX_ISSUER_URL`、`AUTHX_REDIRECT_URI`。
- Authx 端仍受预注册客户端限制，生产启用门禁见
  [运维文档 / 生产就绪清单](../ops/production-readiness.md)。
- `/admin` 当前**没有访问控制**，且资源 policy 整体放开，这是演示环境的刻意
  选择。公开部署前至少应做到其中之一：
  - 只在受信网络或本地开启 `/admin`（用环境变量或 `dev_routes` 控制路由）；
  - 在 `:admin` pipeline 前加 `Plug.BasicAuth` 或要求 `current_user` 存在并
    跳转登录；
  - 把资源上的 allow-all policy 换回按 actor / action 的实际授权规则。

## 11. 回滚

- demo：回退上述文件与迁移（`mix ecto.rollback`），删除 `user_identities` 与
  `users.email`；不改动现有 tokens 表。
- Authx：移除 `:client_apps` 中的 demo 客户端配置；已注册的 demo 客户端可在
  开发库手工删除，不影响 Authx 登录。
- Admin：移除 `router.ex` 中的 `/admin` 作用域与 `AshAdmin.Domain` /
  `AshAdmin.Resource` 扩展，并从 `mix.exs` 删除 `ash_admin`。

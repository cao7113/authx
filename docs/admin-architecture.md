# Admin 后台运营身份架构

## 当前状态

Admin 已从 Accounts 领域中独立出来，当前实现以 `Authx.Admins` 为后台运营权限边界。

```text
Authx.Accounts.User  认证主体
Authx.Developers     开发者身份
Authx.Admins         后台运营身份
```

一个 User 可以同时拥有 Developer 和 Admin 身份。Admin 不是新的认证 actor，登录和 Ash policy 的 actor 仍然是 `Authx.Accounts.User`。

## 当前数据模型

`admins` 表包含 `id`、唯一的 `user_id`、可为空的 `granted_by_user_id`、`granted_at`、`inserted_at` 和 `updated_at`。

对应资源和 context：

```text
Authx.Admins.Admin
Authx.Admins
Authx.Admins.Checks.AdminCheck
```

## 公共 API

```elixir
Authx.Admins.admin?(user_id)
Authx.Admins.admin_status(user_id)
Authx.Admins.bootstrap(email)
Authx.Admins.grant_admin(actor_id, user_id)
Authx.Admins.revoke_admin(actor_id, user_id)
Authx.Admins.list_admins()
```

`Authx.Accounts.Admins` 和 `set_role/3` 已删除，不保留兼容 API。Admin 权限不再由 User 上的枚举字段表示。

## Web 层结构

管理员 Web 相关代码统一放在 `lib/authx_web/auth/` 下：

```text
lib/authx_web/auth/
├── admin_helper.ex
├── live_admin_auth.ex
├── live_user_auth.ex
├── authentication_overrides.ex
├── oban_resolver.ex
└── plugs/
    ├── admin_actor_plug.ex
    └── require_admin_plug.ex
```

### `AuthxWeb.Auth.AdminHelper`

Web 层管理员访问 helper，统一封装 Web 层对 `Authx.Admins` 的访问：

```elixir
AuthxWeb.Auth.AdminHelper.admin?/1
AuthxWeb.Auth.AdminHelper.unauthorized_path/0
```

`admin?/1` 同时接受 User struct 和 user ID。它已通过 `AuthxWeb` 的 HTML helpers 自动导入，HEEx 页面可以直接调用：

```heex
<div :if={admin?(@current_user)}>
  ...
</div>
```

`AdminHelper` 只负责 Web 适配，不包含管理员授予、撤销、bootstrap 或最后管理员保护等领域规则。

### `AuthxWeb.Auth.RequireAdminPlug`

普通 Plug，在管理员路由的 HTTP 请求阶段检查 `current_user`：

- 未登录用户跳转到 `/`；
- 已登录但不是管理员的用户跳转到 `/sign-in`；
- 管理员继续处理请求。

Router 中通过 `:admin` pipeline 保护 `/admin`、`/admin/dashboard` 和 `/oban`。

### `AuthxWeb.Auth.LiveAdminAuth`

LiveView `on_mount` 认证模块，保护 Ash Admin、Oban Dashboard 和 Phoenix LiveDashboard。

它只在 LiveView 建立时执行一次管理员检查，不注册 `handle_event`、`handle_params` 或 `handle_info` hook，也不订阅 PubSub。管理员权限变化在页面刷新或重新建立 LiveView 连接时生效。

### `AuthxWeb.Auth.AdminActorPlug`

实现 `AshAdmin.ActorPlug`，把当前登录的 `Authx.Accounts.User` 转换为 Ash Admin 使用的 actor、domain 和 resource 配置。它负责 Ash Admin actor 适配，不负责判断用户是否为管理员。

### 其他认证适配模块

- `AuthxWeb.Auth.LiveUserAuth`：普通用户 LiveView 的登录状态处理；
- `AuthxWeb.Auth.AuthenticationOverrides`：Ash Authentication 页面样式和组件覆盖；
- `AuthxWeb.Auth.ObanResolver`：Oban Dashboard 的管理员访问解析。

## Web 层依赖方向

```text
HTTP RequireAdminPlug ─────┐
LiveAdminAuth on_mount ─────┼──> AuthxWeb.Auth.AdminHelper ───> Authx.Admins
ObanResolver ──────────────┘

AshAdmin ActorPlug ───────────────> Authx.Accounts.User
Ash policy ──> Authx.Admins.Checks.AdminCheck ──> admins 表 exists 查询
```

Web 层只通过 `AdminHelper` 查询管理员访问状态；管理员领域操作仍只能通过 `Authx.Admins` context 完成。

## Policy 依赖方向

```text
User/Developer/Audit policy
  -> Authx.Admins.Checks.AdminCheck
      -> admins 表 exists 查询（authorize?: false）
```

`AdminCheck` 不调用需要授权的 Admin action，Admin resource 也不反向依赖 User policy，因此不会形成 policy 递归。

Ash 资源操作的正确性由 Ash policy 保证；Web 层负责进入后台时的 HTTP 和 LiveView 访问检查。当前方案不保证已建立 LiveView 在管理员权限撤销后立即断开，刷新页面后会重新检查。

## 领域边界

以下逻辑继续保留在 `Authx.Admins`：

- `Admin` Ash Resource；
- admins 数据表及查询；
- `bootstrap/1`；
- `grant_admin/2`；
- `revoke_admin/2`；
- 最后一个管理员保护；
- 管理员变更的领域授权规则；
- 管理员记录的审计和业务约束。

未来如需抽取 `ash_admin_helper`，建议抽取通用 Web 机制和配置接口，而不是直接抽取 `Authx.Admins` 数据模型与业务规则。

## 已执行的数据库迁移

1. `20261120000000_create_admins.exs`：创建 Admin 表、外键和唯一索引。
2. `20261120000001_backfill_admins.exs`：将旧 `users.role = 'admin'` 幂等回填到 Admin 表。
3. `20261120000002_remove_user_role.exs`：删除 `users.role` 字段。

生产环境必须按顺序执行，不应跳过回填 migration。

## 并发与安全约束

- bootstrap 使用 advisory transaction lock，保证只能初始化一次；
- grant 使用 `admins.user_id` 唯一索引防止重复身份；
- revoke 使用事务锁保护最后一个管理员；
- Admin 的创建和撤销只能经由 `Authx.Admins` context 完成；
- Web 层不依赖管理员角色字段，所有管理员状态来自 `admins` 表。

## 验证与发布

本地验证：

```bash
mix ash.codegen --check
mix precommit
```

生产环境执行：

```bash
mix ecto.migrate
mix ash.codegen --check
mix precommit
```

发布后应检查 Admin 回填数量、管理员后台访问、grant/revoke、最后管理员保护，以及刷新后权限重新检查是否符合预期。

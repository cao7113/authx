# 运维入口

本目录按职责整理环境与发布、账户/客户端运维、OIDC 上线门禁和签名密钥操作。

- [环境与发布运行手册](runbook.md)：本地开发/测试、Compose、CI、本地生产与 Fly.io。
- [生产就绪清单](production-readiness.md)：当前 OIDC 能力、产品缺口和正式发布门禁。
- [签名密钥手册](signing-keys.md)：ID Token RSA 密钥、JWKS、持久化和当前限制。

## 开发账号

本地开发首次准备可运行 `mix dev.setup`：创建/迁移开发数据库、初始化管理员，
并注册 `config/dev.exs` 中配置的 OIDC 客户端。已有数据库时，可单独运行
`mix dev.developer` 检查并注册客户端。开发凭据只用于本地开发，不能用于可被外部
访问的环境。

## 管理员

管理员只能在受信任的 release remote shell 或 IEx 中初始化。注册用户后：

```elixir
{:ok, user} = Authx.Accounts.fetch_user_by_ref("admin@example.com")
{:ok, user} = Authx.Ops.bootstrap_admin_user(user)
```

`bootstrap_admin_user/1` 用于首次受信任的管理员 bootstrap，并会手动确认该用户；
日常管理员授权应通过受限的管理界面完成。执行前核对用户身份和目标环境。
Ash Admin、LiveDashboard (`/admin/dashboard`) 和 Oban 受管理员访问策略保护。

第一次启动还没有管理员时，可通过 production release 的 remote shell 操作：

```sh
bin/authx remote
```

不要把生产密码写入命令行参数、脚本、日志或仓库。

## Developer 与 OIDC 客户端

Developer 是在现有 Authx 用户上授予的独立角色，与 admin 可并存。管理员通过
受限运维入口授予已有用户 developer 权限：

```elixir
Authx.Ops.bootstrap_developer("developer@example.com", "admin@example.com")
```

该调用要求目标用户已存在，且第二个参数必须能解析为管理员。当前没有开发者
客户端管理控制台；`/settings/apps` 是最终用户查看和撤销自己 OIDC consent 的
页面，不是开发者客户端管理入口。客户端由 remote shell 中的 `Authx.Ops`
操作：

```elixir
Authx.Ops.ensure_client(
  "developer@example.com",
  "Example App",
  ["https://app.example.com/auth/user/authx/callback"]
)
```

`ensure_client/3` 会注册客户端，或核对同名客户端配置是否一致；不匹配时返回
`{:error, {:client_mismatch, details}}`，不会静默覆盖。默认只注册公开客户端
(`token_endpoint_auth_method: "none"`) 和 `authorization_code` grant。

领域层也提供有 actor/归属策略保护的客户端读取、创建和修改入口。示例：

```elixir
developer = Authx.Developers.get_developer_by_user_ref("developer@example.com")
{:ok, client} = Authx.Oauth.Clients.fetch_by_name(developer, "Example App")

Authx.Oauth.Clients.update(developer, client, %{
  redirect_uris: ["https://app.example.com/new-callback"]
})
```

回调 URI 与客户端认证方式在资源 action 校验；grant、response type 和 scope
的完整约束仍有缺口。当前没有停用/重新启用客户端的语义，也没有可由开发者
调用的删除入口。不要把更新客户端配置、删除记录或撤销 developer 角色说成
令牌/业务会话即时失效。详见[生产就绪清单](production-readiness.md)和
[OIDC 客户端管理设计](../oidc-client-management.md)。

`Authx.Ops` 是 remote shell 和 Mix task 的运维层，不应从 Web 应用中调用。
它解析用户和 developer 身份后，以相应 actor 调用领域函数；所有写操作仍受
Ash 资源策略约束。

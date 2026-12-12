# OAuth 2.1 与 OIDC Server 架构与客户端管理

## 定位与原则

Authx 是面向**超级个人开发者**的独立身份服务：一个人开发和运营多个应用，希望统一用户身份，同时保持应用接入的安全和日常管理的简洁。安全优先，但不为了假设的团队场景提前建设复杂平台。

Authx 将**管理员（admin）**和**开发者（developer）**作为独立角色：管理员管理 Authx 本身的资源并手动授权用户成为 developer；developer 管理自己接入 Authx 的应用，并拥有独立的开发者控制台。客户端归属于 developer，同一个 Authx 用户可同时拥有两种角色。

> [!NOTE]
> 文中「当前」表示代码已具备的能力；「建议/目标」表示架构演进方向或待实施的调整。生产安全门禁另见 [运维文档 / 生产就绪清单](ops/production-readiness.md)。

---

## OAuth 2.1 与 OIDC Server 架构

### 1. 核心理念：单一 Server 实例 + Scope 隔离

在 OAuth 2.1 与 OIDC 的协议模型中，**OIDC 是构建在 OAuth 2.0/2.1 之上的身份认证层**（通过 `openid` scope 触发签发 `id_token` 与开放 `/userinfo` 端点）。同一个 Authorization Server 天然可以同时签发 OIDC 身份令牌和普通 OAuth 资源访问令牌（例如 `mcp`）。

权限隔离依靠的是**客户端配置与 Scope 校验**，而不是拆分成多个 Server 实例：
- 每个注册的 `Client` 只能申请其允许的 scopes 子集。
- 每次授权与令牌请求都会校验请求的 `scope`。
- 普通 OIDC 应用无法申请 `mcp` scope，MCP 客户端也可以只申请 `mcp` scope，互不干扰。

### 2. 当前实现与合并建议

**当前代码状态**：
- 代码中存在两个基于 `AshAuthentication.Oauth2Server` 的模块，共享同一套底层资源（`User`、`Client`、`AuthorizationCode`、`RefreshToken`、`Consent`）和 `Authx.Secrets` 密钥配置：
  - `Authx.Oauth.Server`（`lib/authx/oauth/server.ex`）：`scopes: ["mcp"]`，挂载在 `/oauth`（`ProtocolRouter` 与 `oauth2_server_consent_routes`），用于兼容 MCP / 纯 OAuth 2.1 客户端。
  - `Authx.Oauth.Oidc.Server`（`lib/authx/oauth/oidc/server.ex`）：`scopes: ["openid", "email", "profile"]`，用于 `BearerPlug` / `RequireScopePlug` 校验，并配合 `AuthxWeb.OidcController` 提供 OIDC 端点。
- 两者均已关闭动态客户端注册（`dcr_enabled?: false`, `cimd_enabled?: false`），共用 `sign_in_path: "/sign-in"`。

**建议重构方向（单一 Server）**：
- 将 `Authx.Oauth.Server` 与 `Authx.Oauth.Oidc.Server` **合并为一个模块**，统一管理所有允许的 scopes：
  - 若仍需兼容 MCP 客户端：`scopes: ["openid", "email", "profile", "mcp"]`。
  - 若不再服务 MCP 客户端：仅保留 `scopes: ["openid", "email", "profile"]`。
- 将 `router.ex` 中的 `BearerPlug`、`RequireScopePlug`、`oauth2_server_consent_routes`、`ProtocolRouter` 以及 `Authx.Secrets` 中的 `secret_for` 全部指向这同一个模块，消除重复配置。

### 3. 路由组织与标准说明

OAuth 2.0 / OIDC 标准**不强制规定** `/oauth` 或 `/oidc` 等路径前缀，唯一有硬性路径要求的是 **Discovery 元数据端点**（`/.well-known/openid-configuration`）。标准客户端会通过 Discovery 自动发现 `authorization_endpoint`、`token_endpoint`、`userinfo_endpoint` 与 `jwks_uri`。

合并 Server 模块后，路由可按以下方式平滑处理：
- **保持现有双前缀共存（零破坏性）**：
  - `/oauth/*`（`ProtocolRouter` 与 `oauth2_server_consent_routes`）继续服务 MCP 或纯 OAuth 2.1 客户端。
  - `/oidc/*` 与 `/.well-known/openid-configuration`（`AuthxWeb.OidcController`）继续服务 OIDC 依赖方（RP）。
- **仅保留 OIDC**：若确定不再需要 MCP / 纯 OAuth 2.1 服务，可直接移除 `/oauth` 与 `oauth2_server_consent_routes`，仅保留 `OidcController` 路由。

OIDC scope 的校验与 claim 语义见 [OIDC Scope 实现说明](oidc-scopes.md)，签名密钥运维见 [签名密钥手册](ops/signing-keys.md)。

---

## 概念与角色

### Authx 内部角色
- **Authx 用户（`Authx.Accounts.User`）**：在 Authx 拥有账号、可向 Authx 认证的人（`role` 为 `user` 或 `admin`）。
- **管理员（`admin`）**：负责 Authx 运维、系统资源、用户及角色授权管理，包括手动授予 developer 资格。admin 职责不隐含 developer 身份。
- **开发者（`developer`）**：经管理员手动授权的现有 Authx 用户，通过开发者控制台管理自己名下的客户端应用。
- **客户端用户（End-User）**：使用接入应用的人。通过 Authx 登录时即 OIDC 的最终用户；应用应按 `(issuer, sub)` 关联本地账号并建立自己的会话。

### 协议参与方
- **身份提供方 / 授权服务器（OP / AS）**：Authx，负责认证最终用户、征求授权、签发授权码与令牌，并发布 Discovery 与 JWKS。
- **客户端 / 依赖方（OAuth Client / OIDC RP）**：请求登录或资源访问的应用实例，使用 `client_id` 标识。
- **资源服务器（Resource Server）**：验证 Access Token 并提供受保护资源的服务（如 OIDC 的 UserInfo 端点或 MCP 服务）。

ID Token 供客户端验证用户身份，Access Token 用于访问指定资源，两者不可互换。

---

## 关系与授权流程

```text
管理员 ──手动授权──> 已有 Authx 用户 + developer 角色
                              │
                       开发者控制台
                              └─注册并拥有──> 客户端记录（client_id、回调、scope）

最终用户 ──使用──> 客户端应用（RP） ──授权请求──> Authx（OP / AS）
   │                     ▲                         │
   └──── 登录并同意授权 ──┴────── 授权结果 ─────────┘
                         │
                         └─ 验证身份后建立应用自己的用户记录和会话
```

1. **客户端注册**：用户获授 developer 角色后，通过开发者控制台（或 `/api/v1` 管理 API）注册客户端。本地开发可用 `mix dev.developer`。
2. **发起授权**：最终用户从应用发起登录，应用携带 `state`、`nonce` 与 PKCE 跳转至 Authx。
3. **认证与同意**：Authx 校验客户端与回调 URI，必要时引导用户登录并确认授权范围（已有覆盖该 scope 的 consent 时可跳过同意页）。
4. **兑换令牌**：应用在回调校验 `state`，使用 PKCE verifier 兑换授权码，并验证 ID Token 的签名、`issuer`、`audience`、时效与 `nonce`。
5. **会话与撤销**：应用按 `(issuer, sub)` 建立本地会话。用户可在 Authx 的 `/settings/apps` 页面自助撤销已授权应用的 consent（仅影响后续授权请求，不即时吊销已签发令牌，详见 [用户侧 OIDC 授权撤销](oidc-consent-revocation.md)）。

---

## 客户端管理与安全约束

- **客户端归属**：`Authx.Oauth.Resources.Client` 的 `developer_id` 为必填外键，创建与更新均以当前有效 `Developer` 作为 actor，归属不可通过输入篡改。
- **安全校验**：回调 URI 必须是带 host 的 HTTPS（或本机回环地址的 HTTP）且不含 fragment；`token_endpoint_auth_method` 只允许 `none`；`grant_types` 只允许 `authorization_code`；`response_types` 只允许 `code`；`scope` 限定为 `openid` / `email` / `profile` / `mcp`。
- **关闭动态注册**：DCR 与 CIMD 均已关闭，面向自动化的客户端管理由绑定到 User 的 API Key 通过 `/api/v1` 提供（详见 [Developer 控制台与 API Key](developer-console.md)）。
- **软停用机制**：停用客户端写入 `disabled_at`，协议层将其视为未知 `client_id`，已签发令牌在过期前继续有效，重新启用即可恢复。

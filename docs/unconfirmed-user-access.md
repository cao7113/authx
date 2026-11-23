# 未确认用户确认流程

## 1. 背景

Authx 使用 Ash Authentication 的 confirmation add-on，并在密码策略中启用：

```elixir
require_confirmed_with :confirmed_at
```

当密码正确但 `confirmed_at` 为空时，Ash Authentication 返回 `UnconfirmedUser`，不会把用户作为已认证用户登录。

当前项目选择方案 A：未确认用户不建立正常登录状态，而是进入专属确认页面。

参考：[Ash Authentication Confirmation Tutorial](https://ash-authentication.hexdocs.pm/confirmation.html#blocking-unconfirmed-users-from-logging-in)

## 2. 当前实现

### 2.1 登录和注册

默认 Ash Phoenix LiveView 表单会在 `Form.submit/2` 内消费认证错误，未必进入 `AuthController.failure/3`。为了能够统一创建 pending session 并执行 HTTP 重定向，当前密码登录和注册页面使用普通 controller 页面：

```text
GET  /sign-in
POST /auth/user/password/sign_in

GET  /register
POST /auth/user/password/register
```

认证失败由 `AuthController.failure/3` 处理：

```text
UnconfirmedUser
  -> 创建 pending confirmation session
  -> 重定向 /auth/please-confirm
```

普通邮箱或密码错误仍显示通用错误，不创建 pending session。

注册时账户已经创建，但尚未确认。注册不视为登录成功，用户直接进入确认流程。

### 2.2 确认页面

```text
GET  /auth/please-confirm
POST /auth/please-confirm/resend
```

pending session 保存：

- `user_id`：重发时的可信身份来源；
- 邮箱：用于确认页展示；
- 创建时间：为后续过期策略保留。

确认页行为：

- 有效 pending session：显示邮箱和重新发送按钮；
- 无效或缺失 pending session：清理状态并跳回 `/sign-in`；
- 重发接口不接受客户端提交的邮箱或用户 ID；
- 重发前重新读取用户，并确认账户仍未确认；
- 确认成功后用户回到登录页重新登录，不自动建立登录状态。

### 2.3 其他现有认证入口

- Magic Link 仍然保留，并通过合法 token 完成邮箱确认和登录；
- 密码重置入口仍然保留；当前 `reset_password_with_token` 在 `auto_confirm_actions` 中，因此未确认用户可以通过合法密码重置 token 恢复并确认账户；
- `/oauth/*`、`/oidc/*` 和 bearer API 的未确认用户门禁尚未扩展实现，不能把密码策略检查当作这些协议入口的完整保护。

## 3. 当前安全边界

目前已经覆盖：

- 密码登录不能为未确认用户建立正常认证状态；
- 注册后的未确认账户不能表现为已登录；
- sign-in token 的密码策略检查仍由 Ash Authentication 负责；
- 确认页和重发接口不信任客户端提交的邮箱；
- 确认页没有有效流程状态时不会展示邮箱或提供重发操作；
- Magic Link 和密码重置继续使用 Ash Authentication 的 token 校验流程。

当前尚未覆盖：

- API bearer token 的统一 confirmed-user 门禁；
- OAuth Server 的 `/oauth/authorize`、consent 和 token exchange 门禁；
- OIDC Server 的 `/oidc/authorize`、`/oidc/token` 和 `userinfo` 门禁；
- 外部 OAuth provider 的 `email_verified`、upsert 和 identity linking 策略；
- 确认邮件重发限速、幂等和 abuse prevention；
- 面向 OIDC Server 的安全审计事件和告警。

## 4. 风险说明

### 4.1 重发滥用

当前重发功能尚未加入限速。生产环境不能直接依赖内存计数器，需要先评估多节点部署下的共享状态、故障降级和邮件供应商保护方案。

### 4.2 OAuth/OIDC 协议边界

`require_confirmed_with` 主要保护 Ash Authentication 的认证 action，不等于 OAuth/OIDC 资源访问层的全局门禁。未来实现 OAuth/OIDC 保护时，至少要验证：

- 未确认用户不能进入 consent；
- 未确认用户不能签发 authorization code；
- 未确认用户不能换取 access token 或 ID token；
- 未确认用户不能访问 userinfo；
- `email_verified` 必须严格反映 `confirmed_at`。

### 4.3 邮箱信息

注册接口是否显示 `has already been taken` 属于产品和隐私策略取舍。当前保持 Ash 默认行为，不在本阶段继续改动；如果生产要求防止邮箱枚举，应结合注册、登录、重置密码和重发确认邮件统一设计，而不是只修改一条错误文案。

## 5. 后续优化方向

按风险和收益排序：

1. **补齐行为测试**：覆盖未确认登录、注册跳转、确认成功、重发、密码重置、Magic Link，以及 pending session 失效场景。
2. **验证生产邮件流程**：确认 token 过期、一次性消费、邮件发送失败和重复请求的行为。
3. **调研并实现重发限速**：优先评估 Elixir/Phoenix、Oban、数据库或 Redis 生态中的成熟方案，确认多节点和故障场景后再实现。
4. **补齐 OAuth/OIDC 门禁**：先为 authorize、consent、token exchange 和 userinfo 编写未确认用户测试，再实现最小必要检查；不要先加入未经验证的全局 Plug。
5. **设计安全审计**：定义确认失败、重发、确认成功、密码重置和 OAuth 授权相关事件，明确脱敏、保留期限、访问控制和告警。
6. **再评估邮箱枚举策略**：如果威胁模型要求隐藏账户存在性，应统一处理注册、登录、Magic Link、密码重置和确认邮件重发的响应差异。

每个方向单独实现、单独测试，并运行 `mix precommit`。当前实现的最小闭环已经完成，后续优化不应重新引入一套复杂认证组件，除非测试证明现有 controller 边界无法满足需求。

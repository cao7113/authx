# Developer 控制台与 API Key

> 状态：**P1 已验收；P2 / P3 / P4 已实现，待审核**。
> 本文按当前代码整理，描述已实现能力与后续可执行计划。
> 相关文档：[OAuth 2.1 / OIDC 架构与客户端管理](oidc-client-management.md)、
> [Admin 后台运营身份架构](admin-architecture.md)、
> [生产就绪清单](ops/production-readiness.md)。

## 1. 当前实现总览

| 能力 | 状态 | 入口 |
|---|---|---|
| Developer 控制台与访问控制 | 已实现（P1 已验收） | `/developer` |
| 客户端列表 / 详情 / 创建 / 修改 | 已实现（P1 已验收） | `/developer/clients` |
| API Key（标准 `ApiKey` 策略） | 已实现，待审核 | `/developer/api-keys` |
| 管理 API（JSON:API + OpenAPI） | 已实现，待审核 | `/api/v1` |
| 客户端创建/修改审计 | 已实现 | `client.registered` / `client.updated` |
| API Key 创建/删除审计 | 已实现 | `api_key.created` / `api_key.deleted` |
| 客户端停用 / 启用 | 已实现（P2） | `/developer/clients/:id`、`/api/v1` |
| `grant_types` / `response_types` / `scope` 白名单校验 | 已实现（P2） | 资源层校验 |
| 同一 developer 下客户端重名约束 | 已实现（P2） | 唯一索引 + 字段级校验 |
| 同一用户下 API Key 重名约束 | 已实现 | 唯一索引 + 字段级校验 |
| 删除 API Key | 已实现 | `/developer/api-keys` |
| developer 撤销 / 停用（管理员侧） | **未实现** | Ash Admin / 运维 |
| API Key per-key scopes | **未实现（后续）** | — |
| 普通用户自助 API Key | **未实现（P5）** | — |
| 机密客户端 / client_secret | **未实现（非目标）** | — |

当前测试基线：`mix precommit` **150 passed**；`mix ash.codegen --check` 通过。

## 2. 角色与访问边界

| 主体 | `/developer` | 管理自己的 client | 创建 API Key | 调用 `/api/v1` |
|---|---|---|---|---|
| 匿名 | 跳 `/sign-in` | 拒绝 | 拒绝 | 401 |
| 普通 user | 跳 `/` | 拒绝 | 拒绝（当前阶段） | 403 |
| 有效 developer | 允许 | 允许 | 允许 | 允许自己的 client |
| 被停用 developer | 跳 `/` | 拒绝（每次操作重新查库） | 拒绝 | 403 |
| admin（无 developer 身份） | 跳 `/` | 拒绝 | 拒绝 | 403 |
| admin + developer | 允许（按 developer 身份） | 允许 | 允许 | 允许自己的 client |

原则：

- **Admin 身份不隐含 developer 身份**，反之亦然。
- **页面入口不是安全边界**：每个 LiveView 写操作和每个 API 请求都经过资源层
  `Authx.Developers.Checks.ActiveDeveloper` 与所有权策略。
- **API Key 只证明“是哪个 User”**，不证明 developer 资格；developer 资格由资源层
  单独检查。
- API Key 不能用于 Ash Admin、Oban、LiveDashboard 或浏览器登录。

## 3. Developer 控制台

### 3.1 路由

`lib/authx_web/router.ex`：

```elixir
scope "/developer", AuthxWeb.Developer do
  pipe_through :browser

  ash_authentication_live_session :developer_routes,
    on_mount: [{AuthxWeb.Auth.LiveDeveloperAuth, :developer_required}] do
    live "/", ClientsLive, :index
    live "/clients", ClientsLive, :index
    live "/clients/new", ClientNewLive, :new
    live "/clients/:id", ClientLive, :show
    live "/api-keys", ApiKeysLive, :index
  end
end
```

### 3.2 页面

**客户端列表**

- 只列出当前 developer 名下的客户端，使用 LiveView stream。
- 卡片整卡可点击，右侧有“管理客户端”CTA。
- 展示名称、scope、`client_id`、首个回调地址、其余回调数量、更新时间。
- 空状态引导注册第一个客户端。

**注册客户端**

- 开放字段：`client_name`、`redirect_uris`（每行一个）。
- 固定使用 `Authx.Oauth.Clients.default_attrs/2` 的安全默认值并在页面只读展示：
  `authorization_code` / `code` / `none` / `openid email`。
- 成功后跳转详情页，显著展示 `client_id`；不展示任何 secret。

**客户端详情 / 修改**

- 左侧宽栏展示 `Client ID`、编辑表单和生命周期操作；右侧只读信息每行一个字段。
- 可修改：`client_name`、`redirect_uris`、`scope`（`openid` 固定，`email` /
  `profile` / `mcp` 勾选）。
- 只读：授权方式、响应类型、认证方式、创建/更新时间。
- 标题旁显示“使用中 / 已停用”；生命周期卡片提供停用（二次确认）与重新启用。
- 不提供删除；停用即 `disabled_at` 软状态，可随时恢复。
- 跨 developer 的 id 统一按 `:not_found` 处理。

### 3.3 访问控制

- `AuthxWeb.Auth.LiveDeveloperAuth`：LiveView mount 时检查当前 `User` 是否有
  `status = :active` 的 developer 记录，并 assign `:current_developer`。
- `AuthxWeb.Auth.DeveloperHelper`：模板/导航使用 `developer?/1`、`developer/1`。
- 写操作仍由资源策略重新查库，不依赖 mount 时缓存。

### 3.4 审计

客户端创建/修改在 `Authx.Oauth.Clients` 内与写操作同事务记录：

| 事件 | 时机 | metadata |
|---|---|---|
| `client.registered` | 客户端创建 | `client_name` |
| `client.updated` | 客户端修改 | `client_name` |
| `client.disabled` | 客户端停用 | `client_name` |
| `client.enabled` | 客户端重新启用 | `client_name` |
| `api_key.created` | API Key 创建 | `name`、`expires_at` |
| `api_key.deleted` | API Key 删除 | `name` |

审计记录不包含完整 API Key、`api_key_hash`、授权码或 token。

## 4. API Key

### 4.1 定位与实现

API Key 复用 AshAuthentication 标准策略，不自建生成/校验逻辑：

- 资源：`Authx.Accounts.ApiKey`（`api_keys` 表）
- 策略：`Authx.Accounts.User` 的 `api_key :api_key`
- 认证：`AshAuthentication.Strategy.ApiKey.Plug`
- 生成：`AshAuthentication.Strategy.ApiKey.GenerateApiKey`

Key 形如 `authx_<base62(token)>_<base62(crc32(token))>`；token 为 32 字节随机数 +
16 字节 UUID。记录 ID 已编码进 key，认证时解码后按主键查找，因此不需要额外的
`prefix` 列。

只有 `sha256(token)` 存入 `api_key_hash`（`binary`、`sensitive? true`、
`public? false`）。明文只在创建返回记录的 `__metadata__.plaintext_api_key` 中出现
一次。

### 4.2 字段与生命周期

| 字段 | 说明 |
|---|---|
| `name` | 用户可读名称，必填，默认 `"API key"`；同一用户下唯一 |
| `expires_at` | 必填；控制台默认 90 天，可选 30 / 90 / 365 天 |
| `last_used_at` | 成功使用时间；最多每分钟更新一次 |
| `valid` | 计算：`expires_at > now()` |

- 删除使用 `:delete` action 物理删除，Key 立即失效；删除释放名称，可重新创建同名
  key。删除记录不保留 `last_used_at` 等历史，审计 `api_key.deleted` 保留 name 与 id。
- `User.has_many :valid_api_keys ... filter expr(valid)` 使过期的 key 无法
  完成 `sign_in_with_api_key`。
- 认证成功后 `AuthxWeb.Auth.TouchApiKeyPlug` 调用
  `Authx.ApiKeys.touch_api_key/1` 节流更新 `last_used_at`。

### 4.3 领域入口

`lib/authx/api_keys.ex`：

```elixir
Authx.ApiKeys.list_api_keys(user)
Authx.ApiKeys.fetch_api_key(user, api_key_id)
Authx.ApiKeys.create_api_key(user, %{name: ..., expires_at: ...})
# => {:ok, {api_key, plaintext}} | {:error, ...}
Authx.ApiKeys.delete_api_key(user, api_key)
# => {:ok, api_key}
Authx.ApiKeys.touch_api_key(api_key)
```

`create_api_key/2` 与 `delete_api_key/2` 在事务内写入审计记录。`user_id` 由
`Authx.Accounts.ApiKey.Changes.SetOwnerFromActor` 从 actor 写入，不接受外部输入。

### 4.4 策略

```elixir
bypass AshAuthentication.Checks.AshAuthenticationInteraction do
  authorize_if always()
end

# 当前阶段：仅有效 developer 可创建
policy action(:create) do
  forbid_unless Authx.Developers.Checks.ActiveDeveloper
  forbid_if AshAuthentication.Checks.UsingApiKey
  authorize_if expr(user_id == ^actor(:id))
end

policy action(:read) do
  authorize_if expr(user_id == ^actor(:id))
end

policy action(:delete) do
  forbid_if AshAuthentication.Checks.UsingApiKey
  authorize_if expr(user_id == ^actor(:id))
end
```

即：

- 普通用户当前不能创建 key（P5 再开放）。
- API Key 不能创建或删除任何 API Key（包括它自己），必须回到浏览器 session。
- 每个用户可拥有多个 key，按用途独立删除。

### 4.5 控制台行为

- 创建后明文 assign 到当前 LiveView socket，只渲染一次；不进入 flash、URL、日志或
  数据库。
- 提供复制按钮与“我已保存”；离开或刷新后无法再次查看。
- 列表只展示名称、状态、创建/过期/最后使用时间；不展示 hash 或明文。
- 删除需要二次确认，下一次 API 调用立即失败；删除释放名称。

### 4.6 迁移

| 迁移 | 内容 |
|---|---|
| `20261207022433_add_api_key_auth_strategy.exs` | 初始 `api_keys` 表、hash 唯一索引 |
| `20261207030948_add_api_key_console_fields.exs` | `name`、`last_used_at`、timestamps；`user_id` NOT NULL；当时新增的 `revoked_at` 已被下一条迁移移除 |
| `20261207074933_add_client_lifecycle.exs` | `oauth_clients.disabled_at`；唯一索引 `(developer_id, client_name)`；迁移前检测重名 |
| `20261207080729_unique_api_key_names.exs` | 唯一索引 `(user_id, name)`；迁移前检测重名 |
| `20261207131606_remove_api_key_revoked_at.exs` | 移除未使用的 `revoked_at`（改为直接删除） |

### 4.7 固定 API Key（本地开发 / 自托管部署）

AshAuthentication 只提供随机生成：格式写在
`AshAuthentication.Strategy.ApiKey.GenerateApiKey` 内，`AshAuthentication.Base`
是私有模块，没有“给定 token 生成 key”的公开接口。为满足固定值的需求，
`Authx.ApiKeys.Fixed` **镜像**了该格式，并用一个走真实 `/api/v1` 认证的测试
兜底：库升级导致格式变化时测试会失败，而不是悄悄生成不可用的 key。

格式与配置：

- 明文：`authx_<base62(token)>_<base62(crc32(token))>`，`token = sha256(seed) <> UUID(id)`。
- 配置：`config :authx, :fixed_api_key`，各字段可用环境变量覆盖：
  - `AUTHX_FIXED_API_KEY_ID`（默认 `00000000-0000-4000-8000-00000000a9e1`）
  - `AUTHX_FIXED_API_KEY_SEED`（默认 `authx-development-api-key`）
  - `AUTHX_FIXED_API_KEY_NAME`（默认 `dev`）
  - `expires_at` 默认 2150 年，避免本地反复重建。
- `MIX_ENV=prod` 下若仍使用源码里的默认 seed 会直接报错；部署必须设置
  `AUTHX_FIXED_API_KEY_SEED`（默认值公开在仓库里，不能用于生产）。
- 通过 `Ash.Seed.seed!/3` 直接写库，绕过 action；创建时补写一条
  `api_key.created` 审计（metadata 含 `"fixed" => true`）。

使用方式：

```sh
# 本地开发：mix dev.setup 会执行 step，并打印
mix dev.developer

# release 内也可调用领域函数
bin/authx eval 'Authx.ApiKeys.Fixed.ensure_for_email!("admin@example.com")'
```

```sh
curl -H "Authorization: Bearer $AUTHX_API_KEY" \
  http://localhost:4000/api/v1/clients
```

重复执行是幂等的：seed/id 不变则 key 不变；行被删除会按同一值重建；同一 id
属于其他用户或 seed 改变时会先删除旧行再创建。轮换 key 只需更换
`AUTHX_FIXED_API_KEY_SEED`。固定 key 适合内网/自托管和运维脚本，公网部署请
按需限制其权限与有效期。

## 5. 管理 API（JSON:API）

### 5.1 依赖

```elixir
{:ash_json_api, "~> 1.0"},
{:open_api_spex, "~> 3.16"}
```

`Authx.Oauth.Domain` 启用 `AshJsonApi.Domain`；`Client` 启用
`AshJsonApi.Resource` 并定义路由。

### 5.2 端点

| 方法 | 路径 | 说明 |
|---|---|---|
| `GET` | `/api/v1/clients` | 列出自己的客户端 |
| `GET` | `/api/v1/clients/:id` | 查看自己的客户端 |
| `POST` | `/api/v1/clients` | 创建客户端 |
| `PATCH` | `/api/v1/clients/:id` | 修改客户端 |
| `PATCH` | `/api/v1/clients/:id/disable` | 停用客户端 |
| `PATCH` | `/api/v1/clients/:id/enable` | 重新启用客户端 |
| `GET` | `/api/v1/open_api` | OpenAPI 文档（匿名可读） |
| `GET` | `/api/docs` | Swagger UI |

不提供删除端点；停用为软状态，可重新启用。

请求/响应使用 JSON:API：

```http
POST /api/v1/clients
Authorization: Bearer authx_...
Content-Type: application/vnd.api+json

{"data":{"type":"client","attributes":{
  "client_name":"My App",
  "redirect_uris":["https://app.example.com/callback"]
}}}
```

响应属性由 `default_fields` 白名单控制，不包含 `developer_id`、`api_key_hash` 或
其他内部字段。

### 5.3 认证与状态码

Pipeline（`lib/authx_web/router.ex`）：

```elixir
pipeline :api_key do
  plug AshAuthentication.Strategy.ApiKey.Plug,
    resource: Authx.Accounts.User,
    source: :header,
    required?: false

  plug AuthxWeb.Auth.TouchApiKeyPlug
  plug AuthxWeb.Auth.RequireApiKeyPlug, public_paths: ["/open_api"]
end

scope "/api/v1" do
  pipe_through :api_key
  forward "/", AuthxWeb.ApiRouter
end

forward "/api/docs", OpenApiSpex.Plug.SwaggerUI,
  path: "/api/v1/open_api",
  default_model_expand_depth: 4
```

| 情况 | 状态 |
|---|---|
| 缺失 / 无效 / 过期 / 已删除 key | 401 |
| 有效 key，但用户不是有效 developer | 403 |
| 访问其他 developer 的 client | 403 或 404（策略过滤） |
| 字段校验失败（非法 scope / grant / response、重名） | 422（`AuthxWeb.ApiErrorHandler` 映射字段错误） |
| `/open_api` 无 key | 200 |

API Key 只用于 `/api/v1`，不加入 `:browser` pipeline，也不影响 OAuth 协议 `:api`
pipeline。

### 5.4 读取范围

`Client` 的普通 `read` 策略仍允许登录用户读取客户端元数据（供 `/settings/apps`）。
API Key actor 另加一条限制：

```elixir
policy [AshAuthentication.Checks.UsingApiKey, action_type(:read)] do
  forbid_unless relates_to_actor_via([:developer, :user])
  authorize_if always()
end
```

写操作继续复用 `:register`（`ActiveDeveloper`）和 `:update`（`ActiveDeveloper` +
所有权）策略。

### 5.5 OpenAPI

- `AuthxWeb.ApiRouter` 使用 `open_api: "/open_api"` 生成 OpenAPI 3 文档。
- Swagger UI 挂载在 `/api/docs`。
- 测试已覆盖 `/api/v1/open_api` 可匿名读取且可生成。

## 6. 安全约束与已知限制

已落实：

- 所有权与 developer 资格全部在资源层检查；Web 和 API 共用同一批 action。
- `Client` 的 `:update` 策略同时兼容 `User` 与 `Developer` actor：

  ```elixir
  authorize_if expr(developer_id == ^actor(:id) or developer.user_id == ^actor(:id))
  ```

- API Key 明文只展示一次；数据库只存 hash；审计不含敏感值。
- API Key 不能自我创建/删除；删除立即失效，由资源层策略校验。
- API Key 读取客户端受 developer 与所有权约束。
- 跨 developer 的 Web 访问按不存在处理。
- 停用客户端由 `Authx.Oauth.Preparations.HideDisabledFromProtocol` 在协议读取时
  过滤；authorize/token 将其视为未知 `client_id`（`invalid_client`），控制台与
  `/settings/apps` 的普通读取仍可见。已签发 token 不受影响。
- `SupportedConfig` 在资源层拒绝不支持的 grant/response/scope；
  `UniqueClientName` 将重名错误落到 `client_name` 字段；数据库唯一索引
  `(developer_id, client_name)` 兜底并发创建。
- API Key 名称按用户唯一：`UniqueNamePerUser` 将错误落到 `name` 字段，
  唯一索引 `(user_id, name)` 兜底；删除后名称释放，可重新创建同名 key。

已知限制 / 后续处理：

| 限制 | 处理计划 |
|---|---|
| `/api/v1` 与 OAuth 端点无速率限制 | 生产加固阶段统一接入限流 |
| Swagger UI 当前总是挂载 | 生产加固阶段按配置关闭或限制访问 |
| developer 停用/撤销仍无管理界面 | 管理员侧补充 suspend/revoke 与审计 |
| API Key 无 per-key scopes | P5 或按需引入 |
| `/api/v1/me` | 可选，按需增加小 Controller |

## 7. 验证

```bash
mix ash.codegen --check
mix precommit
```

关键测试文件：

```text
test/authx/oauth/clients_test.exs                     # 归属、更新、审计、生命周期、校验、唯一性
test/authx_web/live/developer/clients_live_test.exs   # 控制台客户端流程、停用/启用、scope
test/authx_web/oidc_routes_test.exs                   # 协议拒绝停用客户端；旧 token 仍有效
test/authx/api_keys_test.exs                          # API Key 生命周期、策略、名称唯一、删除
test/authx/api_keys/fixed_test.exs                    # 固定 key 派生、幂等、真实 /api/v1 认证
test/authx_web/live/developer/api_keys_live_test.exs  # API Key 控制台、重名字段错误、删除
test/authx_web/api/clients_api_test.exs               # /api/v1 认证、范围、创建/修改、停用、422、OpenAPI
```

## 8. 后续可执行计划

### 8.1 P2：客户端生命周期、校验与唯一性（已实现）

**目标**：控制台/API 可以停用与重新启用客户端；所有入口拒绝不支持的配置；同一
developer 下客户端名称唯一。

1. **数据模型**
   - `oauth_clients.disabled_at`（`utc_datetime_usec`，可空）。
   - 唯一索引 `(developer_id, client_name)`；迁移先检测现有重名并报错，不自动
     改写数据。
   - `Client` 增加 `disabled_at` 属性与 `disabled?` 计算。

2. **资源 action**
   - `update :disable` / `update :enable`，`accept []`，写/清 `disabled_at`。
   - 策略与 `:update` 相同：`ActiveDeveloper` + 所有权（兼容 User / Developer
     actor）。
   - `Authx.Oauth.Clients.disable/2`、`enable/2`，事务内写审计
     `client.disabled` / `client.enabled`。

3. **协议层拒绝停用客户端**
   - `Client` 的 `:read` 改为显式 `primary? true` 的主读取 action，挂
     `Authx.Oauth.Preparations.HideDisabledFromProtocol`；仅当
     `context.private[:ash_authentication?]` 为真时过滤 `is_nil(disabled_at)`。
   - authorize / token 的 `Ash.get` 走该 preparation，停用客户端按未知
     `client_id` 返回 `invalid_client`；控制台与 `/settings/apps` 的普通读取
     不过滤。
   - 已签发 token 在过期前继续有效；consent 保留；重新启用立即恢复。

4. **配置白名单**
   - `Authx.Oauth.Validations.SupportedConfig`：
     - `grant_types ⊆ ["authorization_code"]`
     - `response_types ⊆ ["code"]`
     - `scope ⊆ ["openid", "email", "profile", "mcp"]`
   - `mcp` 属于 `Authx.Oauth.Server`，OIDC 使用前三者；两个服务共用
     `oauth_clients` 表，因此白名单取并集，否则现有 MCP 客户端无法登记。
   - 应用于 `:register` 与 `:update`，控制台、API、mix task 共用。
   - 控制台开放 scope 勾选（`openid` 固定），grant/response 只读展示。

5. **UI / API**
   - 列表显示“已停用”徽标；详情显示状态并提供停用（二次确认）/启用。
   - JSON:API 增加 `PATCH /api/v1/clients/:id/disable` 与 `/enable`。
   - 重名与非法 scope/grant/response 返回 422 + 字段指针；
     `AuthxWeb.ApiErrorHandler` 将字段校验类错误从 400 映射到 422。

6. **测试**
   - 停用后授权请求被拒；重新启用恢复；已有 token 不受影响。
   - Web 与 API 都拒绝非法 grant/response/scope；重名在 Web/API 均为字段错误。
   - 同一 developer 不能重名，不同 developer 可同名。

### 8.2 生产加固

1. **限流**：对 `/api/v1/*`、`/oauth/*`、`/oidc/authorize`、`/oidc/token` 增加按
   key / IP 的限流与失败审计；阈值纳入生产就绪清单。
2. **Swagger 暴露**：按配置控制 `/api/docs`，生产默认关闭或仅内网可访问。
3. **管理员侧 developer 生命周期**：补充 suspend/revoke developer 的 Ash Admin
   操作与审计；确保撤销后控制台下一次操作失败。
4. **审计与监控**：API Key 使用失败、停用客户端授权失败、限流命中进入告警；
   日志继续排除 key、hash、token、授权码。

### 8.3 P5：对普通用户开放 API Key

1. 移除 `ApiKey` 创建策略中的 `ActiveDeveloper` 限制。
2. 新增 `/settings/api-keys`，复用现有创建/列表/删除组件与 `Authx.ApiKeys`
   领域入口。
3. 将 `RequireApiKeyPlug` 的“必须是 developer”判断下移到具体路由/资源策略，
   避免误伤未来的普通用户 API。
4. 定义普通用户可用的 API 与权限模型；在引入 per-key scopes 前先明确最小权限。

### 8.4 可选能力

- `/api/v1/me`：返回当前 key 的 user id、developer 状态、key 名称与过期时间。
- API Key scopes：`clients:read` / `clients:write`，通过
  `actor.__metadata__.api_key.scopes` 在策略中检查。
- 机密客户端 `client_secret_basic`：按现有威胁模型文档的前置条件实施。
- `expires_at` 索引与过期 key 清理任务。

## 9. 待确认事项

| 编号 | 事项 | 当前建议 |
|---|---|---|
| D1 | 客户端停用语义 | 已按 §8.1 实现：停用拒绝新授权/token，旧 token 自然过期，不删数据 |
| D2 | 同一 developer 下 `client_name` 唯一 | 已实现唯一索引；迁移遇重名会中止并列出冲突行 |
| D11 | Swagger UI 生产是否公开 | 生产默认关闭或限内网 |
| D12 | 控制台路由命名 | 维持 `/developer` |

P2 已按 §8.1 落地，等待审核；后续可执行项见 §8.2 与 §8.3。

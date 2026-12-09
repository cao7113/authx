# OAuth 2.1 / OIDC 架构与客户端管理

## 定位与原则

Authx 是面向**超级个人开发者**的独立身份服务：一个人开发和运营多个
应用，希望统一用户身份，同时保持应用接入的安全和日常管理的简洁。
安全优先，但不为了假设的团队场景提前建设复杂平台。

目标将**管理员**和 **developer** 作为独立角色：管理员管理 Authx 本身
的资源并手动授权用户成为 developer；developer 管理自己接入 Authx 的
应用，并有自己的前端控制页面。客户端归属于 developer。同一个现有
Authx 用户可同时拥有两种角色，初期通常由同一个人承担。

**评价：** 这个划分合理：身份、权限和操作入口都与职责一致，同一人使用
也不必共享管理员权限给开发者流程。当前代码已实现 developer 角色、客户端
归属、客户端创建/修改 action、独立开发者控制台、API Key 与 `/api/v1`
管理 API；停用/重新启用、grant/response/scope 完整校验、developer 撤销
和面向普通用户的 API Key 仍待完成。首版不引入组织、多所有者、应用审核或
开发者自助注册；以后可以按需扩展 API 和工具。实现细节与后续计划见
[Developer 控制台与 API Key](developer-console.md)。

文中「当前」表示代码已具备的能力；「建议」和「待实现」不是已有功能。
本地试运行不等于面向公网的正式生产。生产安全门禁另见
[运维文档 / 生产就绪清单](ops/production-readiness.md)。

## OAuth 2.1 与 OIDC 架构

Authx 有两个用途不同、共享底层客户端数据的授权服务器：

| 服务器 | 用途 | 路由与能力 |
|---|---|---|
| `Authx.Oauth.Server` | OAuth 2.1 资源授权，面向 API、MCP 等资源 | `/oauth/*`；scope 为 `mcp`；动态注册关闭 |
| `Authx.Oauth.Oidc.Server` | OpenID Connect 身份提供方（IdP），供第三方依赖方（RP）登录 | discovery、`/oidc/jwks`、`/oidc/authorize`、`/oidc/token`、`/oidc/userinfo`；scope 为 `openid`、`email`、`profile`；DCR 与 CIMD 关闭 |

`Authx.Oauth.Server` 处理资源访问授权；OIDC server 在 OAuth 授权码流程上增加
身份认证语义，签发由 RS256 签名的 ID Token 并发布 JWKS。ID Token 用于客户端
验证用户身份，access token 用于访问指定资源，两者不可互换。OIDC scope 的
校验与 claim 语义见[scope 实现说明](oidc-scopes.md)，签名密钥运维见
[签名密钥手册](ops/signing-keys.md)。

两种流程共享 `Authx.Oauth` 领域中的 Client、Consent、AuthorizationCode 和
RefreshToken 资源。协议实现位于 `lib/authx/oauth/`，与 `Authx.Accounts` 的
用户身份和 `Authx.Developers` 的开发者资格分离；客户端必须归属有效 developer。

## 概念和角色

### 人和账号：Authx 内部角色

- **Authx 用户**：在 Authx 有账号、可以向 Authx 认证的人。代码使用
  `Authx.Accounts.User` 表示账号，其 `role` 当前为 `user` 或 `admin`。
- **普通用户**：使用 Authx 登录和授权的用户，不因登录而获得开发者或
  管理员权限。当前代码的 `role=user` 表示非管理员；目标模型中一个
  用户也可另外具有开发者身份。
- **管理员（admin）**：Authx 中 `role=admin` 的用户，负责 Authx 运维、
  系统资源、用户及角色授权管理，包括手动授予和撤销 developer 资格。
  admin 职责不隐含 developer 身份，也不是默认的客户端所有者；管理员
  账号须另行获授权才能使用 developer 功能。
- **客户端应用开发者（developer）**：开发、配置和维护接入应用的人或
  团队。目标首版以经管理员授权的现有 Authx 用户为主体，通过专用控制台
  管理自己名下的客户端；不需要再注册另一个登录账号。当前代码已实现独立
  developer 记录、客户端归属和开发者控制台；本地开发仍可用
  `mix dev.developer`，生产环境保留受限 remote-shell 运维。
- **客户端用户**：使用某个接入应用的人。使用 Authx 登录时，此人也是
  OIDC 的最终用户；应用可以为其建立自己的用户记录、会话和业务权限。
  客户端用户与 Authx 用户可对应同一个人，但它们属于不同系统的数据，
  不必使用相同的本地用户 ID。管理员也可以作为普通最终用户登录自己的应用。

Authx 的管理员权限不会自动成为客户端应用的管理员权限；反过来，应用
内的管理员也不会因此成为 Authx 管理员。各应用自行决定业务授权。
「唯一管理员」是当前使用方式，不是代码强制的数量限制；现有角色管理
支持为其他用户授予管理员权限。

### 协议参与方

- **身份提供方 / 授权服务器（OpenID Provider / Authorization Server）**：
  Authx 负责认证最终用户、征求授权、签发授权码和令牌，并发布 discovery
  与 JWKS。
- **最终用户 / 资源所有者（End-User / Resource Owner）**：操作浏览器、
  在 Authx 认证并决定是否授权的人；并不等同于应用开发者。
- **客户端 / 依赖方（OAuth Client / OIDC Relying Party，RP）**：请求
  登录或用户信息的应用实例，使用注册得到的 `client_id` 标识。它不是
  一个 Authx 用户账号，也不是人；`client_id` 本身不是秘密或身份凭据。
- **用户代理（User-Agent）**：承载登录和重定向的浏览器等；它不是
  OIDC 客户端注册记录。
- **资源服务器（Resource Server）**：验证 access token 并提供受保护资源
  的服务。当前 OIDC 场景中的 UserInfo 端点由 Authx 提供；其他业务 API
  是否作为资源服务器及其授权方式需单独设计。

`openid` 是 OIDC 身份请求；`email` 请求邮箱相关声明；`profile` 请求标准资料
声明（当前下发 `updated_at`）。scope 的完整语义见
[OIDC Scope 实现说明](oidc-scopes.md)。
ID Token 供客户端验证用户身份，access token 用于访问指定资源；
两者不能互换。客户端按已验证的 `(issuer, sub)` 识别外部身份，不应仅
按 email 自动合并账号。当前实现发布 `public` subject；应用内部用户 ID
及角色仍由各应用管理。

## 关系和流程

```text
管理员 ──手动授权──> 已有 Authx 用户 + developer 角色
                              │
                       开发者控制台
                              └─注册并拥有──> 客户端记录（client_id、回调、scope）

最终用户 ──使用──> 客户端应用（RP） ──授权请求──> Authx（OP）
   │                     ▲                         │
   └──── 登录并同意授权 ──┴────── 授权结果 ─────────┘
                         │
                         └─ 验证身份后建立应用自己的用户记录和会话
```

1. **目标：** 用户先使用现有 Authx 认证体系登录；管理员在后台手动授予
   其 developer 角色。该用户通过开发者控制台注册应用并成为其所有者。
   注册后立即可用，没有应用审核，也不等同于用户已同意授权。
   **当前：** developer 角色、客户端归属与开发者控制台已落地，注册须以当前
   有效 developer 或有 developer 权限的用户作为 actor；本地开发仍可由
   `mix dev.developer` 注册，生产环境可在 remote shell 中用
   `Authx.Ops.ensure_client/3` 注册（见[运维入口](ops/README.md)）。
2. 最终用户从应用发起登录，应用带 `state`、`nonce` 和 PKCE 跳转 Authx。
   用户的 Authx 凭据提交给 Authx，而不是客户端应用。
3. Authx 校验客户端和回调，必要时让用户登录并同意所请求的 scope；已有
   覆盖该 scope 的 consent 时，现有实现可能跳过同意页面。
4. 应用在回调校验 `state`，服务端或客户端使用 verifier 兑换授权码；
   验证 ID Token 的签名、issuer、audience、时效及 nonce。
5. 应用按 `(issuer, sub)` 关联本地账号并建立本地会话。退出应用只结束
   应用会话，不自动退出 Authx，也不等于撤销 consent。用户可在 Authx 的
   「已授权应用」页面自助撤销授权；撤销只影响后续授权请求，不结束任何
   会话，也不即时吊销已签发的令牌。设计细节见
   [用户侧 OIDC 授权撤销](oidc-consent-revocation.md)。

## 当前架构与评价

- **账号和授权**：`Authx.Accounts.User` 区分 `user` 和 `admin`；
  已引入独立的 `Authx.Developers` 领域（`Developer` 资源），支持管理员手动
  授予现有用户 developer 资格并按 `user_id` / `email` 查询（撤销功能待停用语义明确后实现）；
  `OauthClient` 保存客户端并通过 `developer_id` 归属某个 developer，
  `OauthConsent` 按用户和客户端保存 scope。
  例如 Authx Demo 客户端使用独立数据库，并以 `(issuer, sub)` 关联本地身份
  （见 [Authx Demo](integrations/authx-demo.md)）。
- **管理入口**：`/admin` 已挂载 Ash Admin，HTTP 入口和 LiveView 均检查
  管理员身份；`Authx.Accounts` 已向 Ash Admin 显示。生产环境没有 Mix，
  开发者授权与客户端操作在 remote shell 中通过 `Authx.Ops` 的
  `bootstrap_developer/2`、`ensure_client/3` 执行（见[运维入口](ops/README.md)）；
  `Authx.Ops` 负责按 email 解析用户和 developer，再调用
  `Authx.Developers` / `Authx.Oauth.Clients`，这些操作仍以解析出的
  admin/developer 作为 actor 走策略。
  普通用户不应能进入管理入口。
- **客户端归属**：`Authx.Oauth.Resources.Client` 的 `developer_id` 为必填外键，
  每个客户端恰好属于一个 developer。创建只经过 `Authx.Oauth.Resources.Client` 的
  `:register` action：actor 必须是当前有效的 `Developer`，归属由 actor
  决定且不能作为输入提交（`developer_id` 不在 accept 列表中，且不可写）。
  读取已放开给任意已登录用户（客户端记录不含凭据，供「已授权应用」页面
  展示元数据），但 `Authx.Oauth.Clients` 的列表与查找会显式按 `developer_id`
  过滤，因此不同 developer 只能读取自己的记录；普通用户、匿名访问
  只能读到客户端元数据，不能执行任何写操作。更新通过 `:update` action（上下文入口
  `Authx.Oauth.Clients.update/3`）执行，接受与注册相同的元数据字段，策略
  同样是「当前有效 developer 且为属主」；归属不能通过输入修改。创建和
  更新时都在资源 action 内校验安全关键项：回调 URI 必须是带 host 的
  HTTPS（或本机回环地址的 HTTP）且不含 fragment，
  `token_endpoint_auth_method` 只允许 `none`；grant_types 只允许
  `authorization_code`、response_types 只允许 `code`、scope 限定为
  `openid` / `email` / `profile` / `mcp`；同一 developer 下客户端名称唯一。
- **动态注册已关闭**：DCR（`/oidc/register`）与 CIMD 都已关闭，discovery
  不再发布 `registration_endpoint`，共享注册令牌机制已移除。共享令牌只能
  证明持有者被管理员告知过该凭据，无法识别是哪个开发者，不能满足归属或
  审计要求。面向自动化的按开发者凭据已由绑定到 User 的 API Key 提供，
  当前只开放给有效 developer，用于 `/api/v1` 客户端管理。
- **客户端管理现状**：创建、修改、停用与重新启用均已实现，覆盖独立开发者
  控制台和 `/api/v1` 管理 API。停用写入 `disabled_at`：协议读取
  （authorize / token）将其视为未知 `client_id`，已签发 token 在过期前继续
  有效，重新启用即恢复。`/settings/apps` 是用户查看并撤销自己 consent 的
  页面，不是开发者客户端控制台。删除 action 存在但没有任何主体被授权调用；
  停用是软状态，不以物理删除替代。细节见
  [Developer 控制台与 API Key](developer-console.md)。

## 开发者与客户端需求

以下为**目标需求**；标注「**已实现**」的部分已在代码中落地，其余尚未实现，
实现形式和待确认事项见本节。

### 开发者身份

- **已实现** developer 是在**现有 Authx 用户**上被授予的独立角色，与 admin
  可同时存在；沿用现有登录、密码、magic link 和会话体系，不创建独立的
  开发者登录账号。「成为 developer」是增加权限，不是替换用户身份或原有角色。
- **已实现** 只有管理员可在后台手动授予已有用户的 developer 角色（撤销待
  停用语义明确后实现）；管理员本人也须显式获得该角色才能使用开发者功能。
  角色授予本身不是 OIDC 客户端注册，也不自动创建应用。
- 授权操作须校验当前真实管理员身份，并记录操作者、目标用户、操作和时间；
  不能由前端提交角色或自行指定授权人。敏感凭据不得进入审计记录。
  （授予记录已保存 `granted_by` 与 `granted_at`，面向管理界面的审计展示待实现。）
- **已实现** 不开放用户自行注册或申请 developer，不引入开发者审批或客户端审核。
  这不改变现有普通用户的注册和登录功能。
- 普通用户的登录、consent 和应用本地账号不依赖开发者资格。撤销开发者
  资格不应隐式删除 Authx 用户、客户端或历史授权记录。
- **已实现（最小数据模型）** 保留现有 `User.role` 的管理员语义，`Developer`
  与 `User` 一对一关联，`status` 表示授权是否有效（当前只会是 `active`）；
  客户端以 `developer_id` 引用该身份。以用户 ID 建立关联，不复制密码或
  邮箱作为登录凭据。
- **已实现** 不向互斥的 `User.role` 枚举加入 `developer`；身份记录和权限检查
  独立于是否显示控制台入口。

### 客户端归属与权限

- **已实现** 一个客户端有且仅有一个开发者所有者（`developer_id` 非空外键）；
  一个开发者可拥有多个客户端。归属只来自已认证的开发者身份（actor），
  不能提交任意 owner ID：`developer_id` 不在创建 action 的 accept 列表中，
  且在资源上不可写。组织归属、多所有者、委托和团队协作暂不实现。
- **已实现（读取、创建与修改）** 客户端读取已放开给任意已登录 actor；开发者
  控制台的列表与查找（`Authx.Oauth.Clients.list/1`、`fetch_by_*`）显式按
  `developer_id` 过滤，因此开发者之间仍互不可见，普通用户和匿名访问
  只能读取客户端元数据，不能执行写操作。客户端创建不需要管理员逐个审核；
  用户对客户端数据的 consent 仍独立存在。客户端 `:update` action 已实现，
  仅当前有效且为该客户端所有者的 developer 可调用；开发者控制台已提供
  列表、详情、创建和修改。
- **已实现** admin 不因拥有 admin 角色而自动作为 developer 创建或管理
  客户端：注册、修改、删除仍要求当前有效的 developer 且为属主；未获
  developer 资格的 admin 不能管理客户端（读取元数据除外）。管理员是否
  需要独立的应急查看、停用或归属转移能力须另行决定并审计，不能混同于
  开发者日常操作。
- 创建、修改和停用需在资源层执行相同的授权、归属和输入校验，覆盖
  开发者控制台与 `/api/v1`；仅限制页面入口不足以隔离数据。创建与修改
  已实现归属、安全关键项（回调 URI、认证方式）、grant/response/scope
  白名单和同 developer 重名校验；停用/重新启用为独立的 `:disable` /
  `:enable` action，复用同一所有权策略。
- 客户端停用、重新启用、所有者停用和归属转移对新授权、未兑换授权码、
  已签发令牌、consent 及应用本地会话的影响必须先定义并测试；不能把
  删除记录或撤销开发者资格等同于所有令牌和会话立即失效。

### 管理后台与开发者控制台

- **admin 后台：** 仅 admin 可访问，统一使用 Ash Admin
  完成用户管理、developer 角色的手动授予和撤销，以及 Authx 系统管理。
  具体复用方式取决于能否安全传递真实登录身份并实施资源策略。
- **开发者控制台：** 已实现为独立前端入口（`/developer`），不是 Ash Admin。
  仅已登录且 developer 角色有效的用户可访问；admin 若未获 developer
  角色也不能进入。普通用户和匿名用户不能进入或直接调用对应操作。
- **控制台当前能力：** 查看自己拥有的客户端列表和详情；注册新客户端，
  展示生成的 `client_id`、回调和固定配置；修改客户端名称、回调地址和
  scope；停用与重新启用客户端（详情页二次确认）；创建、查看并撤销自己的
  API Key。注册即生效，不出现审核页面。
- **协议语义：** 停用后 authorize/token 将客户端视为未知 `client_id`
  （`invalid_client`）；已签发令牌在过期前继续有效，consent 保留，重新启用
  立即恢复。重名、非法 grant/response/scope 在 Web 与 API 都返回字段级错误。
  client secret 仅在机密客户端支持后再设计，当前不展示也不承诺该能力。
- 控制台和后续 API/CLI 共用领域 action、可信 actor 与资源授权。页面、
  LiveView 连接和每次操作均须验证角色及所有权；撤销 developer 角色后
  已打开的控制台不能继续管理，不能仅通过隐藏菜单阻止访问。
- **后续 API 和工具：** 在相同角色及所有权模型上按需建设，不是首版
  控制台的前提，也不能绕过资源层授权。
- 面向自动化的注册和管理凭据应绑定具体开发者，可限制权限和有效期、
  单独撤销并记录操作主体。它与用户登录凭据、OIDC client secret、
  access token 和 `client_id` 不同；不向浏览器插件或前端分发高权限
  管理凭据。详细凭据机制及管理方式待设计。
- 当前本地共享注册令牌无法证明开发者身份。迁移到按开发者归属时须
  停用或替换该入口，或者仅将其保留为明确隔离的本地兼容机制；不得
  声称现有令牌已经提供开发者级授权、归属或审计。

### 待确认的产品决策

- 撤销 developer 资格后，名下客户端是否继续供最终用户登录；如不继续，
  如何处理其已有令牌和应用会话。Authx **用户账号被禁用**或用户撤销
  对客户端的 OIDC 授权，与 developer 角色撤销是不同事件；其立即失效的
  正式生产要求见生产化计划，当前尚未实现。
- 管理员跨开发者的具体管理权限，以及客户端归属转移的授权和审计流程。
- 将来是否允许开发者自助申请、创建团队、协作管理客户端或开放公共注册。
- 面向开发者的 API/CLI 和凭据机制何时进入范围；现阶段不把它们视为已实现。

## 分步实施与迁移建议

以下为实施顺序与当前状态；未完成项仍是待实现计划。详细执行计划见
[Developer 控制台与 API Key](developer-console.md)。

1. 在现有用户认证体系上设计 developer 身份和资源策略（**已完成初始落地**：
   已建立独立 `Authx.Developers.Developer` 资源，实现管理员仅限的手动
   `:grant` 授予及按 `user_id`/`email` 查询，`User.role` 保持不变，
   撤销功能待停用语义明确后实现）。
2. 将 OAuth 2.1 / OIDC 协议资源从 `Accounts` 抽取至独立的 `Authx.Oauth` 领域，
   使 `Accounts` 聚焦于用户身份认证，为后续客户端所有权绑定和控制台建立清晰的领域边界。
3. 为客户端增加开发者归属。迁移前盘点现有客户端，由管理员明确指定其
   所有者；先创建和验证目标开发者，再回填归属并检查无遗漏，最后启用
   所有权约束。不得将无主记录自动分配给当前登录用户，也不能从共享
   令牌推断出开发者。
4. 保留既有 `client_id`、回调、授权码、consent 和用户身份；迁移测试
   要覆盖旧客户端登录及授权连续性。对迁移期间新增注册设置兼容策略：
   在回填与约束切换时暂停旧注册，或提供经过验证的受控归属写入；禁止
   产生新的无主客户端。上线前演练备份、失败处理和回滚，不盲目删除数据。
5. 在 `OauthClient` 上提供明确的开发者 action 和资源授权，满足所属
   客户端的列表、创建、修改和停用。列表、创建、修改、停用与重新启用
   均已实现；停用为软状态，不以物理删除替代。
6. 将客户端名称、回调 URI、允许的 scope、grant 和认证方式的校验放在
   所有入口共用的资源 action 或共享校验层。**已完成**：回调 URI
   （HTTPS 或本机回环 HTTP、无 fragment）、认证方式（仅 `none`）、
   grant/response/scope 白名单和同 developer 重名均在资源 action 校验。
   动态注册已关闭；未来重新启用时必须复用同一校验层，不能绕过资源 action。
7. 增加使用现有会话的独立开发者控制台。**已完成列表、详情、创建、修改、
   停用/启用和 API Key 管理**；具体停用语义见
   [Developer 控制台与 API Key](developer-console.md)。
8. 收敛 Ash Admin 暴露的资源、action 和字段，只提供必要的 Authx 系统
   和用户角色管理操作，避免把内部授权码、令牌或不适用的注册 action
   当作管理界面。当前资源 policy 只有认证交互 bypass，不能假定管理员
   或开发者已获得操作权限。
9. 设计并测试管理操作的授权和实际登录身份传递。Ash Admin 自带 actor
   选择与授权开关，不能把界面上选择的 actor 或关闭授权视为管理员身份
   证明；不能为了表单可用而对外开放 `authorize?: false` 或伪造认证内部
   context。保留管理员入口保护，并在资源层防止非授权主体绕过界面调用。
10. 以开发者会话完成控制台注册；按明确的兼容策略替换或关闭旧共享令牌
   注册入口。未来提供自动化 API/CLI 时，再接入绑定开发者的凭据。

**首版验收：**

- admin 可手动授予、撤销已有用户的 developer 角色；未获授权的 admin
  不能使用开发者控制台，获授权后可同时使用两个独立入口。
- developer 使用现有账号登录，可通过自己的控制台注册和管理客户端；
  注册立即生效，不涉及管理员审核。普通用户和匿名用户不得进入控制台或
  直接调用开发者操作；developer 不因此获得 admin 后台权限。
- 两个 developer 的客户端互不可见、不可修改或停用；伪造 owner ID
  无效。角色撤销后，已有连接和直接请求均不能继续执行开发者操作。
- 无效回调及不支持的配置被拒绝；修改和停用按事先确认的语义生效。
  测试须覆盖直接调用资源 action、前端入口和事件，未来 API 上线时再
  覆盖 API；旧数据迁移后 client ID 与登录流程保持不变。

## 当前本地协议能力

- `/oidc/*` 端点始终挂载并发布 discovery；生产部署需要配置 issuer、签名
  密钥和私钥文件后才能正常签发令牌。discovery 不发布
  `registration_endpoint`，也不提供动态注册。
- 不提供动态客户端注册：`/oidc/register` 路由与共享注册令牌机制已移除。
  客户端由当前有效的 developer 通过开发者控制台或 `Authx.Oauth.Clients.register/3`
  创建，归属由 actor 决定。开发者也可以用 API Key 调用 `/api/v1/clients`
  管理自己的客户端。
- 创建时校验回调 URI 与认证方式：回调必须是带 host 的 HTTPS，或
  `localhost` / `127.0.0.1` / `::1` 的 HTTP，且不允许 fragment；
  `token_endpoint_auth_method` 只允许 `none`。grant_types、response_types
  和 scope 的限制仍待实现。
- 仅支持 `authorization_code`、公开客户端 `none`、S256 PKCE，以及
  `openid` / `email` / `profile` scope；不签发客户端密钥或 OIDC refresh token。
  此限制同样适用于服务端应用的本地测试。
- 授权请求必须使用已登记的完整回调地址。注册信息存入 Authx 数据库；
  developer 资格由管理员手动授予，没有可配置的应用审核。

## 客户端认证与公开客户端威胁模型

### 当前支持范围

- discovery 只公布 `token_endpoint_auth_method=none`；客户端注册 action 也只接受
  `none`。Authx 不签发或验证 `client_secret`、Basic 凭据或 `client_assertion`。
- token 端点收到客户端凭据时，上游返回 `400 invalid_client`（公开客户端错误）；
  引入机密客户端认证时应一并按规范统一状态码和错误头。
- `client_id` 是公开标识，不是凭据。公开客户端可以发起授权，但仅知道
  `client_id` 不足以兑换授权码或取得令牌。
- 防止授权码被冒用依赖回调 URI 精确匹配、S256 PKCE、`state`/`nonce`、用户
  登录与 consent，以及短期、一次性授权码。PKCE 绑定授权码，不等同于客户端认证。
- 上游 `ash_authentication_oauth2_server` 0.4 假定所有客户端均为公开客户端，
  token 端点会拒绝客户端凭据。因此只放开资源层字段校验不会启用机密客户端。

### 威胁与剩余风险

| 情况 | 当前防护或限制 |
|---|---|
| 攻击者修改回调地址或截获授权码 | 注册回调精确匹配；兑换时校验客户端、回调和 PKCE verifier |
| 攻击者只知道 `client_id` | 可发起授权请求，但不能据此取得令牌；仍须通过用户登录、consent 和 PKCE |
| 重复触发授权或无效 token 请求 | 当前缺少速率限制、审计和告警，存在骚扰与资源消耗风险 |
| Consent 钓鱼 | consent 应清楚展示客户端名称、回调来源和 scope；用户需核对授权对象 |
| 客户端设备或日志泄露 verifier、授权码或 token | PKCE 无法防御客户端自身被攻陷；客户端不得记录这些凭据 |
| 假冒公开客户端发起请求 | 协议不能区分真正客户端与仅知道 `client_id` 的程序；由回调绑定、PKCE、consent 缓解 |

授权码流程还校验 scope 子集、response/grant、nonce 和 resource；ID Token 校验
签名、issuer、audience、时效及 nonce。公开客户端的这些防护不能替代限流、审计、
日志脱敏和清晰的 consent 页面。

### 扩展认证方式的前置条件

启用任何机密客户端方式前，必须同时处理：

1. discovery 声明、客户端注册和管理界面的可选认证方式；
2. token 端点对凭据格式、混用方式、认证失败状态码及 `WWW-Authenticate` 的校验；
3. 凭据的安全存储、一次性展示、轮换、撤销和审计；
4. 速率限制、日志脱敏、TLS、正负向测试及运维恢复。

优先推动上游库按每个客户端的认证方式分派校验；Authx 负责客户端策略与凭据
生命周期，不应复制上游授权码、PKCE 和 token 核心逻辑。

### 建议路线

- **先补基础防护**：授权、consent、token 端点限流；审计认证失败与凭据生命周期，
  但日志不得包含 secret、assertion、授权码、verifier 或 token 明文。
- **优先支持 `client_secret_basic`**，`client_secret_post` 仅作为兼容选项。Secret
  应为高熵随机值、只在创建或轮换时展示，存储哈希并恒定时间比较；机密客户端仍
  使用 PKCE。Basic 认证按 RFC 6749 §2.3.1 先对 client ID 和 secret 做
  form-urlencode 再构造凭据；POST 方式的 secret 只能放在 TLS 请求体中，并避免
  被请求日志记录。Secret 至少 256 bit 随机，只存哈希，设置过期/轮换和审计；
  若允许低熵或用户自选 secret，使用 Argon2/bcrypt，比较时恒定时间执行。
  不得在浏览器或移动端保存 client secret。
- **后续考虑 `private_key_jwt`**：需校验 issuer/subject、audience、有效期、
  `jti` 防重放、签名算法白名单和客户端 JWKS 轮换；`iss` 与 `sub` 应等于
  client ID，`aud` 应匹配 token endpoint 或 issuer，`exp` 应很短（例如不超过
  5 分钟），`iat` 应在允许的时钟偏差内；禁止 `none` 和对称算法，不保存客户端
  私钥。若使用 `jwks_uri`，还需防 SSRF、缓存并设定超时。
- **按明确需求再考虑 mTLS 或 DPoP**：mTLS 需要明确反向代理的证书信任边界、
  证书校验与轮换；需要 sender-constrained access token 时应按 RFC 8705 绑定
  证书。DPoP（RFC 9449）是 sender-constrained token 机制，不是客户端认证方式。

不得把 secret 放入浏览器、移动端或 query string；不得用 PKCE 代替客户端认证，
也不得只改 discovery 或接受多个认证机制混用。认证失败应使用一致的
`invalid_client` / `invalid_request` 语义；Basic 认证失败应返回 401 并带
`WWW-Authenticate`。

最小测试需覆盖公开客户端正确 PKCE 成功、携带任意客户端凭据时拒绝且不消耗
授权码、错误回调或 verifier 被拒绝，以及未来启用的每种认证方式之成功、失败、
混用、过期、重放和轮换场景。协议参考：RFC 6749、7523、8705、9449、9700 和
OpenID Connect Core §9。

## 当前本地开发使用

本地开发使用现有开发数据库、用户和开发者身份，不需要注册令牌。首次
准备（创建数据库、初始化管理员并注册 `config/dev.exs` 中配置的本地
OIDC 客户端）：

```sh
mix dev.setup
```

`mix dev.developer` 会根据 `config/dev.exs` 的 `:client_apps` 配置创建或校验
本地 OIDC 客户端。Authx Demo 客户端的 id 为
`00000000-0000-7000-8000-000000000001`，默认回调为
`http://localhost:4001/auth/user/authx/callback`，可用 `AUTHX_DEMO_CALLBACK`
覆盖。重复执行会复用客户端并校验配置一致；若客户端配置不一致，任务会
报错要求先检查或删除。Demo 接入步骤见
[Authx Demo](integrations/authx-demo.md)。

启动服务（开发环境已默认开启本地 OIDC 端点）：

```sh
mix phx.server
```

开发环境 issuer 固定为 `config/dev.exs` 中的 `http://localhost:4000`；如需
改用 `https://authx.s`，请修改该配置，并自行配置本机 DNS、可信证书和仅
本机可访问的代理。不要将开发默认账号或密钥暴露到公网。

固定的 `client_id` 可直接用于发起 authorization code + S256 PKCE 流程。
客户端登录流程见 [OIDC 客户端登录流程](integrations/oidc-client-flow.md)；
客户端认证方式与公开客户端威胁模型见上文；
浏览器插件的登录与 API 授权模型见
[浏览器插件接入 Authx OIDC](integrations/browser-extension-oidc.md)。

## 后续工作

developer 角色、客户端归属、管理员手动授权、独立开发者控制台以及 API Key /
管理 API 已落地。剩余优先级为：客户端停用/启用与配置白名单校验、管理员侧
developer 撤销、限流与 Swagger 暴露控制；执行计划见
[Developer 控制台与 API Key](developer-console.md)。正式生产前仍须完成
[生产就绪清单](ops/production-readiness.md)中的安全门禁。

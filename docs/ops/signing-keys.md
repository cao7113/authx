# OIDC ID Token 签名密钥（`Authx.Oauth.OidcKeyManager`）

本文说明 Authx 如何持有 OIDC 签名私钥、签发 ID Token，以及把公钥发布给
客户端的完整链路。适用于排查签名失败、JWKS 缓存、重启后 token 失效等问题。

相关代码：

- [`lib/authx/oauth/oidc_key_manager.ex`](../../lib/authx/oauth/oidc_key_manager.ex)
- [`lib/authx_web/controllers/oidc_controller.ex`](../../lib/authx_web/controllers/oidc_controller.ex)
- [`lib/authx/secrets.ex`](../../lib/authx/secrets.ex)
- [`config/runtime.exs`](../../config/runtime.exs)

## 定位

`Authx.Oauth.OidcKeyManager` 是 **ID Token 的 RS256 签名密钥管理器**：

- 在进程内持有 RSA 私钥；
- 对外提供 `sign/1` 签发 ID Token；
- 对外提供 `public_key/0` 返回公钥 JWK，供 `/oidc/jwks` 发布。

它只负责 ID Token。OIDC 的 access token 由
`ash_authentication_oauth2_server` 用对称密钥（`oauth2_signing_secret`）
签发和校验，不经过 JWKS，也不由本模块管理。

## 为什么是 RS256

当前实现固定 RS256，主要原因是互操作性，而不是 RSA 在密码学上更先进：

- OIDC Core 要求 OP 支持 RS256，它是规范基线；
- 客户端生态（尤其浏览器插件和其他语言 SDK）对 RS256 的支持最广；
- RS256 + RSA-2048 在当前威胁模型下仍然安全，验签开销对身份提供方不是
  瓶颈。

更现代的 ES256（P-256）或 EdDSA（Ed25519）有更小的密钥和签名、更快的
验签，但客户端支持度不均衡。若要引入：

- 继续保留 RS256 作为基线，不拿掉；
- 在 `Keys`、JWKS、discovery 和客户端验证中同时支持新算法；
- 优先考虑 ES256；EdDSA 需要先确认所有接入方都支持。

算法升级不会改变当前更重要的限制：单密钥、无轮换、没有 `kid` 历史。

## 启动与密钥来源

`Authx.Oauth.OidcKeyManager` 是命名 GenServer，随应用启动：

```elixir
# lib/authx/application.ex
Authx.Oauth.OidcKeyManager
```

启动时 `init/1` 按配置决定私钥：

| 环境 | `:oidc_private_key_file` | 行为 |
|---|---|---|
| prod | `AUTHX_OIDC_PRIVATE_KEY_FILE` 必填 | 读取 PEM 文件；校验必须是 RSA 私钥（`kty == "RSA"` 且含私钥参数 `d`） |
| dev / test | 通常未配置 | 启动时用 `JOSE.JWK.generate_key({:rsa, 2048})` 临时生成 |

随后计算：

- `kid = JOSE.JWK.thumbprint(key)`：RFC 7638 公钥指纹，同一把 key 恒定；
- 公钥 JWK：`JOSE.JWK.to_public/1` 转为 map，再补上
  `kid`、`use: "sig"`、`alg: "RS256"`。

GenServer 状态：

```elixir
%{key: 私钥, kid: kid, public: 公钥JWK}
```

## 生成 prod 私钥文件

使用项目自带的 mix task 生成：

```sh
mix gen.oidc.private_key /secure/path/authx_oidc_private_key.pem
```

行为：

- 生成 RSA-2048 私钥 PEM；
- 文件权限设置为 `0600`；
- 目标文件已存在时拒绝覆盖；
- 输出 `kid`，可用于和 `/oidc/jwks` 返回的公钥对照。

把文件挂载到 release 运行环境，并设置：

```sh
AUTHX_OIDC_PRIVATE_KEY_FILE=/run/secrets/authx_oidc_private_key.pem
```

密钥不要提交到仓库，也不要在每次部署时重新生成——更换密钥会让已签发的
ID Token 立即失效。

## 签发 ID Token

`POST /oidc/token` 在
[`OidcController.token/2`](../../lib/authx_web/controllers/oidc_controller.ex)
中完成授权码兑换后构造 claims：

```elixir
%{
  "iss" => issuer,
  "sub" => user.id,
  "aud" => code.client_id,
  "iat" => now,
  "exp" => now + 300,
  "nonce" => code.nonce
}
```

再按 scope 追加 `email` / `email_verified` / `updated_at`，最后调用：

```elixir
Keys.sign(claims)
```

`sign/1` 固定使用 RS256，并把 `kid` 放入 JWT header：

```elixir
JOSE.JWT.sign(key, %{"alg" => "RS256", "kid" => kid}, claims)
|> JOSE.JWS.compact()
```

## 公钥发布与客户端验证

1. Discovery：`GET /.well-known/openid-configuration`
   - `jwks_uri` = `issuer <> "/oidc/jwks"`
   - `id_token_signing_alg_values_supported` = `["RS256"]`
2. JWKS：`GET /oidc/jwks` 返回

   ```json
   { "keys": [{ "kty": "RSA", "kid": "...", "use": "sig", "alg": "RS256", ... }] }
   ```

3. 客户端用 ID Token header 里的 `kid` 选中公钥，验证 RS256 签名，再校验
   `iss`、`aud`、`exp` 和 `nonce`。

私钥始终留在 Authx 进程内，客户端只需要公钥，这正是不对称签名的意义。

## 为什么用 GenServer

- 密钥只在启动时加载一次，避免每次签名都读文件或生成 key；
- 私钥集中在单进程中，签名调用天然串行；
- 进程崩溃会由 supervisor 重启；prod 指定密钥文件时重启后 key 不变。

## dev/test 与 prod 的差异

| 项目 | dev / test | prod |
|---|---|---|
| 私钥 | 每次启动临时生成 | 从 `AUTHX_OIDC_PRIVATE_KEY_FILE` 加载 |
| `kid` | 每次重启变化 | 稳定 |
| 重启后的旧 ID Token | 无法再验证 | 仍可验证 |
| 客户端 JWKS 缓存 | 重启后可能过期 | 保持有效 |
| 多副本 / 扩缩容 | 各实例密钥不同，相互不认 | 全实例一致 |

因此 prod 必须提供固定私钥文件；dev/test 的临时 key 只用于本地调试。

## 为什么不在生产环境每次自动生成

一个常见的简化想法是：干脆不配置私钥，每次启动都用
`JOSE.JWK.generate_key({:rsa, 2048})` 生成一把新密钥。结论是——
**dev/test 可以，prod 不可以**。

### 密码学层面是安全的

`JOSE.JWK.generate_key/1` 走 Erlang `:crypto` 的 CSPRNG 生成 RSA-2048，
强度和固定的 PEM 私钥没有区别。密钥只存在于进程内存中，没有落盘，反而缩小
了长期泄露面。所以问题不在“密钥不够安全”，而在别处。

### 问题在于 OIDC 信任锚必须是稳定的

OIDC 的验签前提是：客户端从 `/oidc/jwks` 拿到公钥，用 ID Token header 里的
`kid` 选中对应 key 验证签名。这要求签名方和公钥发布方是**同一把、且跨重启
稳定**的密钥。每次自动生成会打破这个前提：

1. **重启让已签发 ID Token 失效。** 当前 ID Token `exp` 只有 300 秒，单实例
   下影响窗口有限，这是唯一“尚可接受”的场景。
2. **多副本/自动扩缩容直接不可用（最严重）。** 每个实例生成不同的 key，
   A 实例签出的 Token 在 B 实例的 `/oidc/jwks` 下无法验证。失败与否取决于
   负载均衡把请求分到哪台机器，属于最难排查的间歇性故障。Fly.io 的
   `auto_start_machines` / `min_machines_running = 0` 与 Docker 多副本都会
   触发这种情况。
3. **客户端 JWKS 缓存。** SDK 按 `kid` 缓存公钥；遇到未知 `kid`，部分实现
   会立即重拉 JWKS，部分则要等缓存 TTL 过期，后者会持续验签失败数分钟。
4. **跨部署无法离线验签。** 依赖 `id_token_hint`、离线校验 ID Token、或
   `at_hash` 校验的场景都会失效。
5. **无法排查、无法轮换。** 内存中的临时 key 事后不可复现，也不存在
   `kid` 历史；而将来做多 key JWKS 轮换时，稳定的 `kid` 正是前提。
6. **“省配置”是假象。** 为了避免第 2 条，你必须隐式假设“单实例、不重启”，
   等于把一个运维约束藏进代码，比一个显式环境变量更危险。

为防止配置路径写错后静默降级为临时密钥，`OidcKeyManager.init/1` 在
`runtime_env == :prod` 且未配置私钥路径时会直接 raise，不会自动生成。

### 折中：首次启动生成并持久化（TOFU）

如果目标只是减少手工配置，可以“首次启动生成、之后复用”：

- 文件存在则读取，不存在则生成并**以 `O_EXCL` 原子写入**（避免并发启动竞争），
  权限 `0600`；
- 必须落在持久卷或 secret 上：Fly 的 `/tmp` 是每台机器私有的，机器重启后
  不复存在（见 `rel/flyio/fly.toml`）；
- 仍需保证单实例，或所有实例共享同一持久存储。

本质上这依然是在维护一把稳定密钥，只是把“配置密钥”换成了“保证存储可靠”，
并没有真正消除约束。

### 当前部署方式

- **Fly.io**：私钥 PEM 以 secret 形式注入 `AUTHX_OIDC_PRIVATE_KEY_PEM`，
  启动脚本 `rel/overlays/bin/server` 每次启动把它写成**同一份** PEM 到
  `AUTHX_OIDC_PRIVATE_KEY_FILE`（默认 `/tmp/...`）。文件只是载体，密钥本身
  固定，不依赖持久卷。
- **Docker Compose**：私钥文件只读挂载到 `/run/secrets/authx_oidc_private_key`。

两者都满足“跨实例、跨重启 `kid` 稳定”。如果将来追求零运维，正确方向是
KMS/HSM 托管签名密钥（`kid` 稳定、私钥不进入进程），而不是放宽密钥来源。

## 当前限制

- **单密钥、无轮换**：JWKS 只返回一把 key，没有 kid 历史列表；替换私钥会
  立即使旧 ID Token 失去验证能力。
- **无密钥版本管理**：没有 `kid` 的多版本并存机制，轮换需要同时修改
  `/oidc/jwks` 的返回结构。
- **算法固定 RS256**：不存在 `none` 或动态算法协商。
- **access token 不在 JWKS 中**：它用对称密钥签发，由 Authx 自己校验。

## 排查要点

- **客户端签名验证失败**：先确认 ID Token header 的 `kid` 是否出现在
  `/oidc/jwks` 返回的列表中；dev 重启后 `kid` 会变化。
- **间歇性验签失败、换一台机器又正常**：几乎可以确定是多实例各自持有不同
  密钥（例如误用了每次启动自动生成）。对比各实例 `/oidc/jwks` 的 `kid` 是否一致。
- **prod 启动失败**：检查 `AUTHX_OIDC_PRIVATE_KEY_FILE` 是否存在、是否为
  RSA 私钥 PEM。
- **JWKS 缓存**：客户端通常缓存 JWKS；dev 频繁重启时需要清缓存或重新拉取。
- **`exp` 很短**：ID Token 当前有效期为 300 秒，验证时注意时钟偏差。

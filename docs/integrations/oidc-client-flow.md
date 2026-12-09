# OIDC 客户端登录流程

Authx 提供 OIDC Authorization Code + S256 PKCE 流程。客户端应使用自己的
用户记录、数据库和会话；用户凭据只提交给 Authx，不应由客户端收集或保存。
具体客户端接入示例见 [Authx Demo](authx-demo.md)。

Authx 发布 discovery、JWKS、授权、token 和 UserInfo 端点：

- `/.well-known/openid-configuration`
- `/oidc/jwks`
- `/oidc/authorize`
- `/oidc/token`
- `/oidc/userinfo`

ID Token 使用 RS256，并包含签发方、用户 subject、客户端 audience、过期时间
及请求绑定的 nonce。只有请求并获批相应 scope 时，才会返回对应的用户声明；
详见 [OIDC Scope 实现说明](../oidc-scopes.md)。

## Authorization Code + PKCE

1. 客户端在 Authx 注册精确的回调 URI，并从自己的服务端或浏览器发起登录。
   请求包含 `client_id`、`state`、`nonce`、所需 `scope` 和 S256
   `code_challenge`。
2. Authx 校验客户端、回调、scope、response type、grant type 和 PKCE 参数。
   用户尚未登录时先在 Authx 完成认证；需要同意时，Authx 显示授权页面。
3. 用户批准后，Authx 生成短时、一次性的授权码，并将其绑定到用户、客户端、
   回调 URI、scope、PKCE challenge 和 nonce，再将浏览器重定向到客户端回调。
4. 客户端回调先校验原始 `state`。客户端服务端向 `/oidc/token` 提交授权码、
   完全相同的回调 URI、`client_id` 和原始 `code_verifier`。
5. Authx 验证授权码未过期、未使用且绑定信息一致，再校验 verifier 对应的
   S256 challenge；成功后消费授权码并返回令牌。
6. 客户端根据 discovery 中的 JWKS 验证 ID Token 的签名、issuer、audience、
   有效期和 nonce，然后按 `(issuer, sub)` 关联本地账号并建立自己的会话。

ID Token 用于验证用户身份，access token 用于访问指定资源，两者不可互换。
不要仅按 email 自动合并账号；用户在 Authx 的 consent 与客户端自己的会话
也彼此独立。退出客户端只结束该客户端会话，不自动退出 Authx 或撤销 consent。

## 客户端认证方式

`token_endpoint_auth_method` 描述客户端调用 token endpoint 时如何证明客户端
身份，不是用户登录方式。Authx 当前 discovery 只公布并接受 `none`，因此客户端
不发送 client secret；应使用 PKCE，并严格匹配回调 URI。PKCE 不能替代机密
客户端凭据保护。

OAuth 还定义 `client_secret_basic`、`client_secret_post`、
`client_secret_jwt`、`private_key_jwt` 和基于双向 TLS 的客户端认证方式；
它们目前不是 Authx 支持的选项。客户端和服务端应以 Authx 实际公布的 discovery
能力为准，不能仅凭标准定义就假设 provider 已支持。

## 当前限制

- 当前支持预注册的公开客户端 `none`；客户端注册入口和运维方式见
  [OIDC 客户端管理](../oidc-client-management.md)。
- 正式生产还需按[生产就绪清单](../ops/production-readiness.md)完成 HTTPS、
  持久签名密钥及轮换、审计、限流、部署和独立安全审查等门禁。
- Authx 授权撤销影响后续授权请求，不会自动终止客户端已有会话或即时吊销
  已签发令牌；如需立即失效，需要 Authx 与客户端共同实现在线校验或等效机制。

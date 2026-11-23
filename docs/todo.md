# todos

- email delivery service connect

- 应该限制 客户端（如 eim）改 user-email，应该仅用于展示和从 authx 同步，因为 要不对齐策略可能就会出现问题！！！

- auth audit logs https://ash-authentication.hexdocs.pm/audit-log.html
- authx 登录有相关 session 或 token 会自动过期吗？多长时间（不同登入渠道）

- 手工测试 eim.s浏览器插件登录(问题：浏览器流程和插件流程不一致，浏览器没有验出 email unverfired 问题，插件验出来了，咋回事呢？？？

## Oauth

- link github，apple...
- developer console

- 客户端（如 eim） 可 一键退出 authx 登录吗，协议层支持研究
- `token_endpoint_auth_method=none`，支持其他类型，如 secret 的
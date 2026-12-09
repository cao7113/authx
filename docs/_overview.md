# Overview

人工维护本文件，未经允许Agent 不要编辑！

## todo

- oauth clients add desc, constraint name unique per developer!
- cient-helper-tool demo, register
- api-key unique name per user if valid

- auth audit logs https://ash-authentication.hexdocs.pm/audit-log.html
- 所有登录入口方法统计，session 或 key 有效期

- 客户端（如 eim） 可 一键退出 authx 登录吗，协议层支持研究
- `token_endpoint_auth_method=none`，支持其他类型，如 secret 的

- prod email delivery service
- google client connect

## 成熟开源 OIDC 认证服务器

（如 Keycloak、Zitadel 或 Authelia）
由它们专门负责 OIDC 协议栈、会话管理和 JWKS 签发
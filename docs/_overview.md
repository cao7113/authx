# Overview

人工手工维护，Agent 不要编辑本文件！！！

什么是 SAML SSO， 与 Oauth/OIDC 的关系

## todo

- 多 OIDC providers 能否是否可以归并到同一个 统一user

- email delivery service connect

- 应该限制 客户端（如 eim）改 user-email，应该仅用于展示和从 authx 同步，因为 要不对齐策略可能就会出现问题！！！

- auth audit logs https://ash-authentication.hexdocs.pm/audit-log.html
- authx 登录有相关 session 或 token 会自动过期吗？多长时间（不同登入渠道）

- 手工测试 eim.s浏览器插件登录(问题：浏览器流程和插件流程不一致，浏览器没有验出 email unverfired 问题，插件验出来了，咋回事呢？？？

- 邀请机制开发

## Oauth

- developer console

- 客户端（如 eim） 可 一键退出 authx 登录吗，协议层支持研究
- `token_endpoint_auth_method=none`，支持其他类型，如 secret 的

## 背景和目标

多个基于elixir + phoenix + ash的 web应用，如 eim, slink等，不想在每个应用里设计维护认证系统

希望方案基于 elixir 生态，并适用接入多语言栈应用客户端，支持浏览器插件客户端

分步实现

### 第一版MVP

- 确认 elixir技术框架
- 支持 password/magic-link
- oauth2 server

### 联合登录

- github
- apple
- google

## 基础知识

- OAuth2 & OIDC
- OIDC server & client
- IDP（Identity Provider）

成熟的开源 OIDC 认证服务器（如 Keycloak、Zitadel 或 Authelia），由它们专门负责 OIDC 协议栈、会话管理和 JWKS 签发
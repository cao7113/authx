# Authx

Authx 是基于 Phoenix 和 Ash 的 OIDC 身份提供方，目标是为多个业务应用提供
统一登录。项目环境包括本地开发、本地测试、Docker Compose 本机验证、本地生产
和 Fly.io 外网正式生产。本地生产运行环境已就绪，外网正式生产仍需独立完成
部署准备和上线门禁。

## 开发

```sh
mix setup
mix phx.server
```

访问 <http://localhost:4000>。开发账号、客户端注册和本地运维说明见
[运维入口](docs/ops/README.md)。

## 文档入口

- [文档总览](docs/_overview.md)：架构、OIDC、客户端接入专题索引。
- [运维入口](docs/ops/README.md)：环境与发布、管理员、developer、OIDC 上线门禁和签名密钥。
- [集成文档](docs/integrations/README.md)：Authx Demo、GitHub 和客户端接入专题。

外网正式生产发布前请先阅读生产就绪清单。本地生产环境已就绪不代表可以直接将
服务暴露到互联网；Dockerfile、CI 通过或存在 Fly.io 配置也不代表外网生产已上线。

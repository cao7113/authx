# 环境与发布运行手册

先确认目标环境，再执行对应操作。开发、测试、Compose、本地生产和 Fly.io 的
数据库、数据及密钥相互隔离。本地生产运行环境已就绪；外网正式生产仍需通过
[生产就绪清单](production-readiness.md)。

## 环境选择

| 环境 | 用途 | 配置和入口 |
|---|---|---|
| 本地开发 | 日常编码、调试、OIDC 联调 | `config/dev.exs`；`mix setup`、`mix phx.server` |
| 本地测试 | ExUnit 测试 | `config/test.exs`；`mix test`、`mix precommit` |
| Docker Compose | 验证 production image、数据库和启动迁移 | `rel/docker/env.docker`、`rel/docker/compose.yaml` |
| 本地生产 | 本机个人日常使用的正式服务 | 工作区私有 [`_local/app.yaml`](../../_local/app.yaml) |
| GitHub Actions CI | PR、main 更新和 tag 发布前验证 | `.github/workflows/ci.yml` |
| Fly.io | 独立的外网正式生产 | `rel/flyio/fly.toml`、Fly secrets、GitHub `production` environment |

开发环境默认访问 <http://localhost:4000>，使用 `authx_dev`；首次准备运行
`mix dev.setup`，已有数据库时可用 `mix dev.developer` 注册或校验开发 OIDC 客户端。
测试环境使用 `authx_test` 和测试邮件 adapter，不启动 Web server，运行前需要
本机 PostgreSQL。

## Docker Compose 冒烟验证

Compose 构建 production release，启动 PostgreSQL 18，并在数据库健康后执行
release migration。HTTP 只绑定 `127.0.0.1`。这是容器化冒烟验证，不是
`MIX_ENV=test`、本地生产或 Fly.io 部署。

在 macOS 本地运行 Docker Compose 前，必须先安装并启动 OrbStack App；Docker CLI
和 Compose 插件通过 OrbStack 提供的 Docker daemon 工作。确认 OrbStack 已启动后，
再按 [Docker 容器测试说明](../../rel/docker/README.md) 准备私钥和 UID/GID，
然后运行 Compose 命令。

首次设置：

```sh
mix gen.oidc.private_key _local/authx_oidc_private_key.pem
id -u
id -g
```

`rel/docker/env.docker` 是仅用于本机容器测试的已提交配置，包含固定测试值，
不能用于生产或暴露到公网。容器读取本机 OIDC 私钥的权限需与该文件中的
`DOCKER_UID` / `DOCKER_GID` 匹配。

Compose 使用 PostgreSQL 18 数据布局 `/var/lib/postgresql` 和独立命名卷。
PostgreSQL 17 的旧卷不会自动迁移；保留旧数据时先备份并执行正式大版本迁移，
不要让 PG18 直接读取 PG17 数据目录。

```sh
task dk:up
task dk:ps
task dk:logs
task dk:down
```

`task dk:down` 会保留数据库卷。不要运行
`docker compose --project-name authx-docker-test --project-directory . --env-file rel/docker/env.docker -f rel/docker/compose.yaml down -v`，
除非明确要删除本机 Compose 数据。默认 Local mailer 不会真实投递邮件；Compose
issuer 示例也不能用于公网生产。

需要一次性 HTTP 冒烟测试时运行 `task dk:smoke`。curl 完成后本次测试容器会停止，
任务退出码表示检查结果，数据库卷保留。

## 本地生产 release

当前本机的启动、环境变量和数据库维护入口以工作区私有
[`_local/app.yaml`](../../_local/app.yaml) 为准。不要复制其中的值或密钥到代码、
镜像、CI 或文档。以下是直接构建 Phoenix release 的通用步骤，不替代本机当前的
服务管理配置。执行变更前确认 issuer、hostname、端口、代理链、独立生产数据库、
持久签名密钥、受控备份和服务管理器；生产流量只能经可信代理访问。

```sh
mix precommit
MIX_ENV=prod mix assets.deploy
MIX_ENV=prod mix release
```

在目标主机或与其 OS/CPU 架构兼容的环境构建。[Dockerfile](../../rel/docker/Dockerfile)
也会构建 production release；Compose 冒烟验证不替代主机上的 release 部署。
直接运行 release 时，由受限的运行环境注入：

| 环境变量 | 用途 |
|---|---|
| `DATABASE_URL` | 独立的生产 PostgreSQL 连接 |
| `SECRET_KEY_BASE` | Phoenix cookie/session 签名密钥 |
| `TOKEN_SIGNING_SECRET` | 用户认证 token 签名密钥 |
| `AUTHX_ISSUER_URL` | 与 discovery 完全一致的 HTTPS issuer |
| `AUTHX_OAUTH_SIGNING_SECRET` | OAuth token/consent 签名密钥，至少 32 字节 |
| `AUTHX_OIDC_PRIVATE_KEY_FILE` | 持久化且权限受限的 RSA 私钥文件路径 |
| `PHX_HOST` | 浏览器访问的主机名，需与 TLS 和 issuer 对齐 |
| `PORT` | 应用监听端口，默认 `4000` |

`AUTHX_ISSUER_URL` 和 `AUTHX_OIDC_PRIVATE_KEY_FILE` 在 production 必填。
`https://authx.s` 只是计划中的本地候选 issuer，不是默认值。不同密钥必须分别
生成和持久保存；当前密钥轮换限制见[签名密钥手册](signing-keys.md)。

备份后执行迁移，再启动 release：

```sh
cd _build/prod/rel/authx
bin/authx eval Authx.Release.migrate
PHX_SERVER=true bin/authx start
```

仓库还提供 `rel/overlays/bin/migrate` 与 `bin/server` 辅助脚本；只有确认它们
已包含在实际构建产物中，才使用 `bin/migrate` / `bin/server`。不要假定应用启动
会自动完成安全的数据库迁移，也不要在生产 release 中运行开发环境的
`mix dev.*` 任务。

本地生产服务必须通过可信代理访问；`config/runtime.exs` 的全接口绑定不代表
只允许本机访问。通过真实客户端网络验证 HTTPS、discovery、JWKS、PKCE 登录和
UserInfo；重启后确认数据库、issuer、密钥及客户端仍可用。实测邮件投递、备份
恢复、release 回滚和密钥恢复；迁移失败时不要盲目回滚 schema 或覆盖数据。
记录 release 版本、迁移结果、配置版本（不记录 secret 值）、验收证据、操作人
和恢复点。完整 OIDC 验收项目见[生产就绪清单](production-readiness.md)。

## GitHub Actions 与 Fly.io

CI 在 `main` 的 push/PR 上运行，并可由 tag 发布工作流复用。它在 Ubuntu 上启动
PostgreSQL 18，运行格式检查、编译、`mix test`，最后构建 production Docker
image。CI 通过只证明自动化检查成功，不代表部署或生产验收完成。

推送 `v*` tag 会触发 `.github/workflows/fly-deploy.yml`：先通过 CI，只有仓库变量
`FLY_DEPLOY_ENABLED=true` 才会部署。`FLY_API_TOKEN` 从 GitHub `production`
environment secret 读取。Fly app、数据库和 Fly secrets 由部署负责人预先配置；
CI 不创建资源。

Fly 配置使用 app `authx`、region `nrt`、内部端口 `4000`，Fly Proxy 强制 HTTPS，
发布前运行 `/app/bin/migrate`。生产 secrets 至少包括 `DATABASE_URL`、
`SECRET_KEY_BASE`、`TOKEN_SIGNING_SECRET`、`AUTHX_OAUTH_SIGNING_SECRET` 和
`AUTHX_OIDC_PRIVATE_KEY_PEM`。secret 值只存 Fly secret store，不写入仓库、
镜像或 GitHub workflow。

```sh
task flyio:st
task flyio:log
task flyio:deploy
```

自定义域名时同步更新 `AUTHX_ISSUER_URL`、`PHX_HOST`、DNS/TLS 和客户端配置。当前
默认邮件 adapter 是 Local，正式外网生产还需真实邮件服务、网络边界、监控、
备份恢复、预发演练和审批；完成条件见[生产就绪清单](production-readiness.md)。

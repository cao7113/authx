# Docker 容器测试

本目录集中 Docker 镜像构建定义及本机 Compose 冒烟测试配置。`Dockerfile` 构建
production release 镜像（CI 也会构建）；Compose 和 `env.docker` 仅用于本机容器
测试，不代表生产部署或安全测试环境。

仓库内的 [`env.docker`](env.docker) 是可直接供 Taskfile 和 Compose 加载的固定测试
配置，无需复制到根目录。它仅供参考和本机容器测试，不可用于生产或公网环境。
仓库不包含 OIDC 私钥；配置中的私钥路径指向本机 `_local/` 下的文件。
测试使用独立 Compose project `authx-docker-test` 和 `env.docker` 中配置的高位主机
端口，不会复用默认 `authx` 项目的数据库卷或占用其 `4000` 端口。`AUTHX_ISSUER_URL`
由 Compose 根据 `HOST_PORT` 自动生成；端口冲突时只需改 `HOST_PORT`。

## 首次运行

需要 Docker Engine、Docker Compose，以及本机生成的 OIDC 私钥。若私钥尚不存在，
从仓库根目录运行：

```sh
mix gen.oidc.private_key _local/authx_oidc_private_key.pem
```

`env.docker` 默认的 `DOCKER_UID` / `DOCKER_GID` 为 `501` / `20`。请核对
`id -u` 和 `id -g` 的输出；若不同，更新这两个值，确保容器能读取本机私钥。
私钥保留在 `_local/`，不要提交。

## 运行

从仓库根目录运行：

```sh
task dk:up
task dk:ps
task dk:logs
task dk:down
```

单独运行 `task dk:smoke` 会启动 db/web 与 curl，等待 web 健康后检查 HTTP 根路径；
curl 结束后停止本次测试的所有容器。任务退出码反映 HTTP 检查结果，PostgreSQL
数据卷仍会保留。

`task dk:down` 会保留 PostgreSQL 数据卷。只有明确要删除本机测试数据时才移除
数据卷：

```sh
docker compose --project-directory . --env-file rel/docker/env.docker \
  --project-name authx-docker-test -f rel/docker/compose.yaml down -v
```

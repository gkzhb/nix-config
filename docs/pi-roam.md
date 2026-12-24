# Pi Roam on devbox

## 安装脚本分析

审阅地址：<https://pi.dev/roam/install.sh>（2026-12-23），脚本 1,739 行、64,123 字节，SHA-256：

```text
83d621414174b6975b06c266656cb9b812957cd9b090d93edf75654a93518213
```

没有执行 `curl | sh`。安装脚本的行为是：

1. 检测 Linux/macOS/Android 和 x64/arm64；Roam server 需要 Node，不支持该脚本中的 musl/Android server 路径。
2. 读取 `https://dl.earendil.com/pi-roam/stable/manifest.json`，下载 Roam、对应主机的 Node/esbuild 和所有平台的 `pi-env` 包。
3. 解压之前检查每个下载包的长度和 SHA-256。**校验值与包来自同一 HTTPS 站点，没有独立签名验证**；这是完整性检查，不是独立的供应链认证。
4. Linux 默认安装到 `~/.local/share/pi/install`（服从绝对路径的 `XDG_DATA_HOME`），建立 `~/.local/bin/pi-roam` 链接，原子切换 `current`/`previous`；升级时保留当前、上一版和运行中使用的版本，删除其他版本及孤立组件。
5. `--machine` 只安装/注册 `pi-env` 机器代理。显式 `--gateway`、`--name`、enrollment code 或交互选择可触发 Radius 注册；已有代理可能在升级中被更新。`--no-enroll` 跳过这部分。
6. 默认非交互的新安装不注册机器，也不自动启动 Roam；交互模式可以启动/重启程序，并询问是否修改 shell 的 PATH。
7. 卸载会停止 Roam、删除安装目录和自己创建的 CLI 链接，但保留 Pi 数据/配置；可能同时卸载自己管理的机器代理并注销 Radius 机器。

**脚本本身没有为 Roam 创建 systemd unit。** `pi-env install` 的机器代理服务与 Roam server 是两回事。

## 本仓库的实现

- `packages/pi-roam-release.json`：固定官方 manifest，不在构建/启动时追踪 latest。
- `packages/pi-roam.nix`：固定发布包 SHA-256，保留官方 Node/esbuild/pi-env 的链接布局；仅修补本机执行的 Linux ELF，其他平台的 daemon 保留给 SSH 远端使用。
- `hosts/devbox/pi-roam.nix`：Home Manager 用户服务和只包含该服务的部署输出。
- `scripts/deploy-pi-roam.sh`：仅部署这一个用户服务，不执行整机 switch，不注册 Radius，不覆盖不相关的手写 unit/CLI。

固定版本：Roam `1.10.0`，build `202612211633`，Node `26.15.1`，upstream commit `dadd95045c6902b9c05c4f19a0e35bd7c788c553`。

服务用前台命令运行：

```text
pi-roam server --pi default --port 8799
```

`pi-roam`（无参数）、`start` 和 `restart` 会使用上游后台 supervisor，不适合放进 `Type=simple`；这里由 systemd 管理进程、重启及子进程组。`Restart=always` 同时处理崩溃与 UI 的正常退出式重启。

devbox 的 HOME 是指向 `/data00` 的软链接，而 `/data00` 属于另一用户。上游会检查配置路径的每个祖先，即使 `pi.json` 不存在也会拒绝。因此配置单独放在 `/var/lib/pi-roam-zhanghaibin.zhb/config/pi/server/default`；CLI 包装器与服务都设置同一个 `XDG_CONFIG_HOME`。部署脚本仅用 sudo 创建这个用户私有的 0700 配置目录，整机激活时由 `pi-roam-config.service` 准备同一路径；不修改 `/data00` 权限、不关闭上游安全检查。数据/状态/缓存仍在用户目录。

Roam 本身只监听 `127.0.0.1:8799`；不开放后端端口。宿主管理的 Nginx 提供 `https://pi.byte.gkzhb.top` 入口（见下文），未配置 Radius。服务以 `zhanghaibin.zhb` 的用户身份运行，`UMask=0077`、`NoNewPrivileges=true`。编码工具需要访问用户文件，不使用 `ProtectHome`/`PrivateTmp`；**这不是隔离沙箱，Roam 与该 Unix 用户共享权限边界**。本机已启用 user lingering，使用户服务可在退出登录后继续运行。

## 构建、部署与检查

先审阅 `flake.nix` 的 substituters/公钥；以下命令只在本次调用接受 flake 配置，不改变全局信任设置。

```sh
just test-pi-roam-service
just build-package pi-roam
just deploy-pi-roam
systemctl --user is-enabled pi-roam.service
systemctl --user show pi-roam.service -p ActiveState -p SubState -p MainPID -p NRestarts
curl --noproxy '*' -I http://127.0.0.1:8799/
```

定向部署现在使用直接指向 Home Manager `home-files` 的 unit/wants 链接，后续整机 Home Manager 激活可以识别并更新；旧链接迁移见 [迁移说明](home-manager-unit-migration.md)。

`just deploy-pi-roam` 将 Nix GC 引用保留在 `~/.local/state/nix/profiles/pi-roam-deployment`，部署 `~/.config/systemd/user/pi-roam.service` 和 `~/.local/bin/pi-roam`。下一次主动执行 `just build-devbox` 也会包含同一个服务，但该命令会激活整个 System Manager/Home Manager，不是本服务部署的必要步骤。

管理命令：

```sh
systemctl --user restart pi-roam.service
systemctl --user stop pi-roam.service
systemctl --user disable --now pi-roam.service
pi-roam status
pi-roam paths --json
```

不要用 `pi-roam stop/restart` 管理这个服务：systemd 会把退出的 server 重新拉起，CLI 的 restart 还可能启动额外 supervisor。`pi-roam apply` 可以正常用于插件更新。

## 本机验证结果

2026-12-23 已执行 `just deploy-pi-roam`：用户服务 `enabled`、`active/running`，监听 `127.0.0.1:8799`，HTTP `200`；BrowserOS 实际打开后显示正常的 **Signed out** 页面。原有 18 项运行中的用户服务仍全部运行。Nix 服务断言、7 项部署回归测试、25 项 just 命令路由测试、systemd unit 验证及格式检查通过。

最初的配置路径权限错误产生了历史重启计数；修正路径后 PID 和计数在最终检查中保持不变。没有注册 Radius，也没有导入模型凭据。

## HTTPS 反向代理

访问 **<https://pi.byte.gkzhb.top>**，需要能访问 devbox（DNS 当前为 `10.37.58.215`）的网络，不是公网可达保证。

- 配置源：`hosts/devbox/nginx/pi-roam.conf`，部署到 `/etc/nginx/conf.d/pi-roam.conf`；Nginx 由宿主管理，不属于 System Manager/Home Manager。
- HTTP 301 跳转 HTTPS，复用 `/etc/nginx/cert_params` 中 `*.byte.gkzhb.top` 证书。
- 代理到 `127.0.0.1:8799`，保留 URI，固定准确 Host，覆盖转发头；支持 WebSocket 和无缓冲流式响应，上传上限 100 MiB。
- 此站点关闭 access log，避免 owner/invite 登录链接记录到 Nginx 访问日志；仍不要公开登录链接。
- 已在 Roam 的 **Coding → Settings → Global → Public address → Host names** 中登记 `pi.byte.gkzhb.top`。此设置持久存储在 Roam 数据中，不是 `pi.json` 选项。还原到新数据目录时需重新登记；不要将上游 Host 改写为 localhost 来绕过准入。未知 Host 仍返回 403。

部署配置（不切换整机、不重启 Roam）：

```sh
sudo install -m 0644 hosts/devbox/nginx/pi-roam.conf /etc/nginx/conf.d/pi-roam.conf
sudo /usr/sbin/nginx -t && sudo systemctl reload nginx
curl --noproxy '*' -I https://pi.byte.gkzhb.top/
```

已验证 nginx -t、HTTP 301、HTTPS 200、TLS 校验成功和浏览器实际 owner 登录后渲染。Nginx 仅 reload，Roam PID 未变化，Itsaplan/RustFS 入口仍正常响应。

## 访问与认证

在 devbox 本机访问 <http://127.0.0.1:8799/>。其他机器可以使用 SSH tunnel：

```sh
ssh -N -L 8799:127.0.0.1:8799 zhanghaibin.zhb@devbox
```

然后打开自己机器的 `http://127.0.0.1:8799/`。需要兼容 Navigation API 的浏览器。

首次登录需要 owner link。在 devbox 上**自己在可信终端**运行 `pi-roam`（服务已运行时只返回连接信息/owner link），通过 tunnel 使用该链接。链接是登录凭据，不要粘贴到仓库、公开聊天或日志报告。`journalctl --user -u pi-roam.service` 也可能包含该链接；部署脚本刻意不打印 journal。

默认不配置模型凭据、不复制已有 Pi CLI 登录文件。后续在 Roam UI 配置模型提供方。声明式密钥应按仓库规范使用 sops-nix，不能将明文 token/API key 放进 Nix store。Radius 是可选的独立接入步骤，当前部署未注册或启用远程访问。

## 数据、升级与移除

默认 Pi 的持久目录：

- 配置：`/var/lib/pi-roam-zhanghaibin.zhb/config/pi/server/default`，用户自行管理；服务不覆盖 `pi.json`。
- 数据：`~/.local/share/pi/pis/default`。
- 状态/日志：`~/.local/state/pi/pis/default`。
- 缓存：`~/.cache/pi/pis/default`。

升级时重新审阅官方 manifest、包内容及 Node 要求，更新 `packages/pi-roam-release.json` 和包版本，再测试、`just deploy-pi-roam`。这是 alpha 产品，升级前备份数据；回退二进制不保证回退数据格式。不要对 Nix 管理的安装运行上游安装/卸载脚本。

移除时先 `systemctl --user disable --now pi-roam.service`，再移除 Home Manager 导入/包声明及 scoped deployment 链接/profile。数据目录默认保留，不执行自动清理。

上游参考：<https://pi.dev/roam>、<https://docs.earendil.com/pi/latest/roam>，发布包中的 `@earendil-works/pi-roam/README.md`。

# Pi Roam

## gkzhb-MBP（macOS）

本机使用同一个固定发布版本，`packages/pi-roam.nix` 为 Apple Silicon 选择官方 Darwin Node/esbuild，不执行 Linux ELF 修补。`hosts/gkzhb-mbp/user.nix` 安装 CLI，并让 Roam 与 Pi CLI 共用本机的 **Magpie** 模型目录；不复制 `auth.json`，也不修改 CLI 默认模型。

本机的 default Pi 通过 Home Manager 加载 npm 发布的 `@gkzhb/pi-roam-session-titles` 和 `@gkzhb/pi-roam-ntfy`（均锁定 `0.1.0`）。用 `pi-roam plugin list` 查看 `gkzhb.sessiontitles`、`gkzhb.ntfy` 的加载状态，不需要再用 npm 安装。Roam 和 Pi Agent 共用由 sops-nix 在运行时解密的 `/run/secrets/common-ntfy`：Roam 通过 `PI_ROAM_NTFY_CONFIG` 直接读取，Pi Agent 通过 Home Manager 管理的 `~/.pi/agent/ntfy.json` 链接读取。只维护 `secrets/common.yaml` 中同一份加密 JSON，明文不会进入 Nix store。Roam 主对话结束时，通知会包含最终回复的前 300 个字符。

`hosts/gkzhb-mbp/services.nix` 声明 `org.nixos.pi-roam` launchd 用户服务，前台运行 `pi-roam server --pi default --port 8798`，随用户登录启动、退出后自动重启。只监听 <http://127.0.0.1:8798/>；没有配置公网入口、Radius 或系统级 daemon。它与当前 Unix 用户共享文件权限，不是隔离沙箱。

launchd 服务显式声明工具环境，不自动继承交互式 fish。工具 PATH 优先 Nix 管理的 Node 24，随后包含用户 / 系统 Nix profile、现有 NVM `v24.21.0/bin`（用于 `bytedcli` 等全局 CLI）、pnpm、Homebrew、Rustup/Cargo、Bun/Go、用户 scripts 与 Emacs 路径。升级 NVM 全局 CLI 安装目录时需同步该路径；不要让 Homebrew 的其他 Node 大版本抢先。`PNPM_HOME` 与 fish 配置一致，并声明 fish、`en_US.UTF-8`、`LESSCHARSET`、`EDITOR=nvim`、`PAGER=less` 和现有 CA 证书路径。

这些变量仅用于本机工具，不把 API Key、代理凭据或 shell 全量环境注入服务；不设置全局 `NODE_OPTIONS`。`pi.shell-env` 的登录 shell 读取只供模型供应商 `$变量` 配置使用，不会改变服务器或 bash 工具的环境。修改 Nix 声明后，正在运行的服务仍使用旧环境，直到正常激活并由 launchd 重新启动。

**部署和配置更新统一使用 `just build-darwin gkzhb-MBP`**（需要 sudo 授权），由 nix-darwin 生成、部署并激活 launchd 服务，由集成 Home Manager 安装 CLI 与模型链接。不要手工生成/修改 plist，或以包构建、临时链接、定向部署代替 nix-darwin 激活；遇到构建或授权阻塞时先报告，不绕过。

历史首次安装采用了手工定向部署，当前尚未执行整机 nix-darwin 激活：固定包以 `~/.local/state/nix/profiles/pi-roam-gkzhb-MBP-package` 保留 GC 引用，CLI 位于 `~/.local/bin/pi-roam`，plist 由 Nix 求值结果手工生成。这不是今后的部署方式。正常激活成功后，确认 `/etc/profiles/per-user/bytedance/bin/pi-roam` 已存在、服务使用新 generation 的包，再清理临时 CLI 链接和 GC 引用；接管成功前不要删除运行所需的引用。

管理命令（不要用上游 `pi-roam start/restart` 再启动另一份 supervisor）：

```sh
launchctl print gui/$(id -u)/org.nixos.pi-roam
launchctl kickstart -k gui/$(id -u)/org.nixos.pi-roam
# 停止当前服务；plist 保留时下次登录仍会启动
launchctl bootout gui/$(id -u)/org.nixos.pi-roam
# 再次启动
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/org.nixos.pi-roam.plist
pi-roam config check
curl --noproxy '*' -I http://127.0.0.1:8798/
```

首次登录：在自己的可信终端运行 **`pi-roam`**（无参数），打开它显示的 owner link。不要把链接粘贴到聊天或日志报告；`~/Library/Logs/pi-roam*.log` 也可能包含凭据。Magpie 需要保持运行（`http://127.0.0.1:3425/v1`），在 Roam 的 **Session defaults** 选择模型；不会自动继承 Pi CLI 默认模型。

2026-12-28 本机定向安装并启动成功：CLI `1.10.0`，`org.nixos.pi-roam` 为 running，TCP 仅监听 `127.0.0.1:8798`，HTTP `200`，模型配置读取共享 Magpie profile。Mac 定向 Nix 检查 10/10、命令路由 25/25、部署脚本 8/8 通过；跨主机综合 Nix 检查在下载输入时超时，未验证通过。

配置/数据/状态/缓存分别位于 `~/.config/pi/server/default`、`~/.local/share/pi/pis/default`、`~/.local/state/pi/pis/default`、`~/.cache/pi/pis/default`。不要对 Nix 管理的安装运行上游安装或卸载脚本。

## zhb-nixos

`hosts/zhb-nixos/user.nix` 为 `zhb` 安装同一个固定版本，并启用 `pi-roam.service`（`systemd --user`）。服务随用户会话启动，只监听 <http://127.0.0.1:8799/>；不会开启 linger、配置反向代理或注册 Radius。它使用用户自己的配置和数据目录，无需 devbox 的 `/var/lib` 配置目录。

常规配置更新使用 `sudo just build-zhb`。首次定向部署未切换整机：unit 和 wants 链接直接指向 Home Manager 的 `home-files`，由 `~/.local/state/nix/profiles/pi-roam-zhb-nixos-home-files` 保留 GC 引用。整机切换成功后，确认 `/etc/profiles/per-user/zhb/bin/pi-roam` 已存在且服务正常，即可删除定向部署留下的 `~/.local/bin/pi-roam` 和上述 GC 链接。

CLI 已可从 `~/.local/bin/pi-roam` 调用，整机激活后也由 Home Manager 安装到用户 profile。以 `zhb` 在可信终端运行 `pi-roam`（不加参数）获取首次登录的 owner link；请在本机浏览器打开该链接，不要粘贴到聊天或日志。已登录后，可以在 **Public address → Sign in another device** 创建其他设备的一次性登录链接。用 `systemctl --user status pi-roam.service` 查看状态时也请避免分享日志中的凭据。

### NewAPI 模型

Roam 的 `~/.config/pi/server/default/models.json` 和 Pi CLI 共用 `dotfiles/.pi/agent/model-profiles/newapi.json`。一次导入整个 `newapi` 供应商：沿用 `https://newapi.gkzhb.top/v1`、`openai-completions` 和每个模型的上下文、输出上限、输入类型、推理级别等参数。模型不需要逐个在网页添加；以后只改共用 profile，再用 `pi-roam config check` 验证。Roam 的通用兼容供应商不会自动从 `/v1/models` 拉目录，也不会继承 Pi CLI 的默认模型设置；在 Roam 的 **Session defaults** 中可一次性选择 `newapi/gpt-6.2-sol`。

Profile 只引用 `$NEWAPI_API_KEY`，不要把 token 写入 JSON 或 Nix 配置。Roam 从用户登录环境读取该变量，不复制 CLI 的 `auth.json`。

### HTTPS 入口

<https://pi.zhb.h.gkzhb.top/> 由 Nginx 在 TCP 443 反代 `127.0.0.1:8799`，支持 WebSocket 和流式响应。TCP 80 只跳转到 HTTPS；80/443 不限制来源 IP，8799 仍仅监听回环。DNS 记录保持 **DNS only**，当前解析到 Tailscale 地址 `100.64.0.16`；能否访问仍由客户端路由和 Tailscale ACL 决定。

1. 在 [Cloudflare API Tokens](https://dash.cloudflare.com/profile/api-tokens) 创建只限 `gkzhb.top` 区域的 API token：权限为 **Zone → DNS → Edit** 与 **Zone → Zone → Read**。不要使用 Global API Key，或把 token 发到聊天。ACME 请求走本机 v2rayA，若设置 token 的来源 IP 限制，要允许该代理实际的出口地址。
2. 从仓库根目录运行 `sops secrets/zhb_nixos.yaml`，保留原有内容，新增以下 YAML 结构并将占位符换成实际 token。保存退出后只提交加密文件；缺少该键时先不要切换系统配置。

   ```yaml
   acme:
     cloudflare-dns-token: "<Cloudflare API token>"
   ```

3. 运行 `sudo just build-zhb`。NixOS ACME（lego）通过 Cloudflare DNS-01 为 `zhb.h.gkzhb.top` 和 `*.zhb.h.gkzhb.top` 签发同一张 Let’s Encrypt 证书并自动续期，成功后重载 Nginx。ACME 单独使用 `1.1.1.1:53` 找到公网 `gkzhb.top` 区域，避开内网 `h.gkzhb.top` 的同名 DNS 区；不改系统 DNS。无需安装 Certbot 或向验证服务器开放 80。首次签发完成前可能暂时提供自签名证书，请不要忽略证书告警登录。
4. 从本机 `http://127.0.0.1:8799/` 登录 Roam，在 **Coding → Settings → Global → Public address → Host names** 添加 `pi.zhb.h.gkzhb.top`（只填域名）。HTTPS 与 Roam 的 Host 校验是独立的；不登记时后端仍返回 403。

检查命令（不使用 `-k`，验证证书）：

```sh
systemctl status acme-order-renew-zhb.h.gkzhb.top.service
curl --noproxy '*' -I http://pi.zhb.h.gkzhb.top/  # 应跳转到 HTTPS
curl --noproxy '*' -I https://pi.zhb.h.gkzhb.top/ # 签发且登记域名后应返回 200
```

## devbox

下文的 `just deploy-pi-roam`、专用配置目录和代理只用于 devbox。

### 安装脚本分析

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

固定版本：Roam `1.12.0`，build `202612251826`，Node `26.15.1`，upstream commit `145f6b3a1f9239e82e587ad60a17290227ae1b55`。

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

## 项目介绍

当前项目是一个 nix flake 仓库，包括多个主机的配置。


## 项目规范

经常使用的命令使用 just cli 来运行，配置见 .justfile 文件

公共构建入口（沿用 `switch`，会构建并激活配置）：

- NixOS：`sudo just build-nixos <host>`
- System Manager：`just build-system-manager <host> [用户名...]`（传入用户名时检查对应 Home Manager 服务；`build-devbox` 和 `build-vps` 分别显式传入 `zhanghaibin.zhb` 和 `zhb`）
- standalone Home Manager：`just build-home-manager <配置名>`（参数为 `homeConfigurations` 中的键，通常是用户名）
- nix-darwin：`just build-darwin <host>`（省略参数默认为 `gkzhb-MBP`）
- 仅构建软件包、不激活：`just build-package <target> [flags...]`

现有 `just build`、`build-zhb`、`build-devbox`、`build-vps`、`build-mido`、`build-home <user>` 等快捷命令保留，内部调用公共入口。命令均使用当前仓库作为 flake 来源，无需依赖固定路径的软链接。

所有 flake 命令显式接受仓库 `nixConfig`：`nix` 和当前 `nixos-rebuild-ng` 使用 `--accept-flake-config`，Home Manager / nix-darwin 使用 `--option accept-flake-config true`，System Manager 使用 `--nix-option accept-flake-config true`。这是单次调用参数，不修改全局信任设置；运行前应审阅 flake 中的缓存及公钥配置。

命令路由回归测试：`just test-justfile`，使用命令替身，不会构建或激活系统。

所有密钥配置，使用 sops-nix 来加密存储，运行时解密使用。

## 关于 nix 配置选项

使用 optnix cli 工具来获取当前系统的各个 nix 工具的配置项。

## Hosts

### home-nixos

在 home-nixos 上，此 git 仓库被软链接到了 /etc/nixos 路径。

可使用 `just build` 来构建

### devbox

在 devbox 上，此仓库被软链接到 `$HOME/.config/system-manager`

使用 system-manager 管理系统包，并通过原生 Home Manager 模块管理 `zhanghaibin.zhb` 的用户配置和用户服务。运行 `just build-devbox` 会一起构建并激活两者，无需再单独执行 Home Manager。

用户配置仍在 `hosts/devbox/user.nix`，复用系统的 nixpkgs 和 overlays；用户包和 Home Manager generation 保留原有 profile 路径。已有账号由宿主管理，配置中的 `users.users."zhanghaibin.zhb".enable = false` 仅提供 Home Manager 所需的身份信息，不让 userborn 接管该账号。

`just build-devbox` 会一起构建并激活两者，成功 switch 后自动检查 `home-manager-zhanghaibin.zhb.service`；失败会打印状态及当前启动的最近 80 行日志，并返回非零退出码。检查脚本 `scripts/check-home-manager.sh` 可在不同 systemd 主机复用，通过 `just check-home-manager <用户名...>` 手动运行，或向 `just build-system-manager <host> <用户名...>` 传入用户（公共入口不设置默认用户，用户名由主机快捷入口或调用者传入）。仅检查系统级 Home Manager 服务，不启动服务、不执行激活；仍应检查用户服务状态，不要仅凭 System Manager 退出成功判断 Home Manager 激活成功。

### gkzhb-vps

与 devbox 一样，`just build-vps` 会通过 System Manager 一起构建并激活 Home Manager，并检查 `home-manager-zhb.service`。用户配置仍在 `hosts/gkzhb-vps/user.nix`；保留现有账号和 profile，不再使用独立的 `just build-home-manager zhb`。

### mido

`mido` 是运行 systemd 的 postmarketOS（aarch64）主机。System Manager 仅管理全局 Nix 软件环境；内核、设备服务、`nix-daemon`、`/etc/nix/nix.conf` 和 apk 软件包仍由 postmarketOS/apk 管理。

postmarketOS 不在 System Manager 上游正式支持的发行版范围内，因此配置显式设置了 `system-manager.allowAnyDistro = true`。使用 `just build-mido` 激活；将需要全局提供的 Nix 软件包添加到 `hosts/mido/modules/default.nix` 的 `environment.systemPackages`。

### gkzhb-MBP

在 gkzhb-MBP 上使用 nix-darwin ，此仓库被软链到 `/etc/nix-darwin`，使用 `just build-darwin` 来构建 nix-darwin。

构建 nix-darwin 的同时也会更新构建 home-manager。

本机的软件安装和 launchd 服务配置必须通过本仓库的 nix-darwin / 集成 Home Manager 声明，并使用 `just build-darwin gkzhb-MBP` 构建和激活。不要以手工生成或修改 `~/Library/LaunchAgents/*.plist`、`nix eval` 后自行落地 plist、临时 CLI 链接或定向部署替代正常激活；仅构建软件包不等于完成安装和服务部署。服务状态检查和已部署服务的日常重启可以使用 `launchctl`，但配置变更仍走 nix-darwin。

如果构建、sudo 授权或无关配置变更阻碍安全激活，应说明阻塞并等待用户处理，不擅自回退到手工部署。只有用户明确授权例外时才采用其他方式。

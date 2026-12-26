# 公共用户密钥与 Pi ntfy

`secrets/common.yaml` 是可被已有主机 age 密钥解密的公共 SOPS 文件。它与 `share.yaml` 和主机专属服务密钥分开；不要把只属于某个主机的密钥放入这里。

## 内容与权限

- 当前包含 `ntfy`：一个加密的完整 JSON 字符串，字段为 `server`、`topic`、`token`、`timeoutMs`。
- `server` 是 HTTPS 服务根 URL（不带 topic 路径）；`topic` 必填，API key 填入 `token`。
- 若仍使用初始占位值（如 `https://ntfy.example.invalid` 或 `REPLACE_ME`），必须先替换才能通知。不要将某台主机的本地凭据自动复制到共享文件。
- `.sops.yaml` 仅对 `common.yaml` 授权 admin、zhb-nixos、gkzhb-MBP、gkzhb-vps、devbox 的现有 age 公钥，不扩大其他文件的解密范围。
- 没有单独 age 公钥的主机（例如 mido）或新增用户，应先配置其密钥，再为这个公共文件加入 recipient 并运行 `sops updatekeys secrets/common.yaml`。

## 手动修改

在 nix-config 根目录运行：

```sh
sops edit secrets/common.yaml
```

编辑 `ntfy` 字符串中的 JSON，不要直接修改运行时文件或将明文写入 dotfiles。使用 `0600` 的本机 age 私钥文件 `~/.config/sops/age/keys.txt`；不要把私钥提交到仓库。SOPS 编辑器可能使用本机临时明文，确保编辑器不把备份或 swap 文件放进仓库。

Nix 只读取密文，sops-nix 在激活时解密完整 JSON，不把凭据拼接进 Nix 表达式、derivation 或 store 中的明文文件。Pi 每次通知重新读取配置，不需要重启插件。

## Home Manager 与主机接入

当前 Mac、devbox 和 zhb-nixos 的声明式配置已接入。devbox 通过 `hosts/devbox/modules/ntfy.nix` 导入共享密钥模块，`hosts/devbox/user.nix` 启用 `dotfiles.pi.ntfy.enable`；保留现有 age 身份、模型 profile 和其他密钥。Home Manager 服务显式依赖 sops 解密，并在激活前检查运行时文件可读。

其他主机如需启用，在已导入 sops-nix 的系统配置中加入（按所在目录调整 import）：

```nix
imports = [
  (import ../../modules/sops/common-user-secrets.nix { user = "zhb"; })
];
```

该模块使用 `config.users.users.<user>.home` 定位现有用户的 age 私钥，以该用户为 owner，将解密 JSON 安装到 `/run/secrets/common-ntfy`，权限 `0400`。单个主机目前只声明一个通知用户；需要不同用户/权限时，应另行设计 secret 实例，不能重复覆盖同名 secret 的 owner。

在该用户已启用 dotfiles 的 Home Manager 配置中启用：

```nix
dotfiles.pi.ntfy.enable = true;
```

不要求启用 Pi 模型 profile 同步。Home Manager 将 `~/.pi/agent/ntfy.json` 链接至运行时 secret，其他 Pi 配置、凭据与安装目录保持不变。

对使用 systemd 解密的 System Manager/NixOS 主机，Home Manager 服务应在 `sops-install-secrets.service` 之后运行，并通过 `after` / `requires` 声明依赖。zhb-nixos 当前由 NixOS 的 `setupSecrets` 激活脚本解密，不需要依赖不存在的服务；Home Manager 会在接管文件前检查运行时密钥可读。

注意：`backupFileExtension` 只备份普通文件，**不自动接管外部软链接**。devbox 旧的 Itsaplan 定向部署链接曾导致 Home Manager 报 `would be clobbered`，与 ntfy 解密无关。修复办法见 [用户服务链接迁移](home-manager-unit-migration.md)。

## 现有文件与首次激活

Darwin 的 Home Manager 配置使用 `backupFileExtension = "before-home-manager"`。首次接管已有普通文件时会改名为 `ntfy.json.before-home-manager`，不删除旧内容；该备份已经存在时停止，不覆盖备份。devbox 使用同样的备份后缀且不覆盖已有备份，避免直接删除当前普通 `ntfy.json`；其他主机沿用其 Home Manager 备份策略。

仅构建或求值不会改变 HOME。当前会话针对性初始化的本机普通文件会在后续 Nix 激活时被正式接管；旧内容以带时间戳的 `.before-home-manager-<时间>` 后缀保留。备份仍可能含旧凭据，限制权限为 `0600`，确认不需要后自行删除。

填写真实配置并确保新增模块、密文文件已被 Git 跟踪后，在当前 Mac 使用现有入口激活（会构建并激活整个 Darwin 配置，需要 sudo）：

```sh
just build-darwin gkzhb-MBP
```

日后更新公共密钥后，在每台启用主机重新激活以更新其解密文件；已有受 Home Manager 管理的链接不会每次生成备份。

devbox 的新配置仍需主动执行 `just build-devbox` 才会解密并由 Home Manager 接管链接。该命令会激活整台主机，不能当作无副作用的构建。最初仅修改和求值配置；后续用户执行主机激活后，SOPS 已安装运行时文件。2026-12-24 修复旧用户服务链接冲突并重试 Home Manager 后，`~/.pi/agent/ntfy.json` 已被正式接管，最终解析到 `/run/secrets.d/4/common-ntfy`（generation 路径会变化）。原文件保存在 `ntfy.json.before-home-manager`，已收紧为 `0600`；运行时密钥为用户所有、`0400`。首次切换前确认 `ntfy.json.before-home-manager` 不存在；完成后检查系统级 Home Manager 服务和链接目标。旧文件/备份可能含凭据，可先自行将权限收紧为 `0600`。

zhb-nixos 使用 `sudo just build-zhb` 激活。首次切换前确认 `~/.pi/agent/ntfy.json.before-home-manager` 不存在，并将现有普通 `ntfy.json` 权限收紧为 `0600`，避免其备份保留较宽的权限。如果现有配置的服务器或令牌与共享配置不同，激活后 Pi 将使用共享配置，原普通文件仍保存在备份中。

不要仅凭链接存在就判断通知可用。

无需解密或激活的模块回归：

```sh
nix eval --accept-flake-config --impure --json --file scripts/tests/test-common-user-secrets.nix
nix eval --accept-flake-config --impure --json --file scripts/tests/test-dotfiles.nix
```

不打印密钥的验收：

```sh
test -r ~/.pi/agent/ntfy.json
realpath ~/.pi/agent/ntfy.json
stat -f '%Sp %Su' /run/secrets/common-ntfy # macOS
```

不要把 `cat ntfy.json` 或 `sops decrypt` 的明文输出贴进日志。尚未完成实际激活时，当前 ntfy 文件只是 `0600` 的本机普通文件，不应声称已受 sops-nix 管理。

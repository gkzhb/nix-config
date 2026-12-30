# 使用 Home Manager 管理 dotfiles

## 职责划分

- `nix-config` 管理软件安装、主机差异和软链接映射。
- `dotfiles/` 是独立 Git 工作区，管理可编辑的软件配置；外层仓库将其忽略，不作为 submodule 或 flake input。
- 配置内容与 Nix 映射分别提交到各自仓库，不要在外层仓库添加 `dotfiles/`。

初始化或更新工作区：

```sh
just update-dotfiles
```

目录不存在时 clone，存在时执行 `git pull --ff-only --no-rebase`（不受全局 `pull.rebase` 影响）。命令不会覆盖非 Git 路径，也不会自动 stash、reset 或丢弃本地修改。不要与裸仓库直接管理 HOME 的方案混用。

## 启用与映射

在 Home Manager 入口导入 `modules/home-manager/dotfiles.nix`，并配置：

```nix
{
  dotfiles = {
    enable = true;
    root = "/absolute/path/to/nix-config/dotfiles";
  };
}
```

`dotfiles.root` 必须是指向本地工作区的绝对路径**字符串**，不要使用会被复制到 Nix store 的路径表达式。模块通过 `mkOutOfStoreSymlink` 建立链接，最终指向可编辑工作区。

默认映射以模块源码为准，可按主机扩展或禁用：

```nix
{ lib, ... }:
{
  dotfiles.configLinks."my-app" = ".config/my-app";
  dotfiles.configLinks."another-app" = lib.mkForce null;
  dotfiles.homeLinks.".some-config" = ".some-config";
}
```

映射键是相对于 `xdg.configHome` 或 HOME 的目标路径，值是相对于 `dotfiles.root` 的来源路径。

### 公共原则

- **目录映射**适合独立配置目录，新增文件即可生效；保持 `recursive = false`，避免拆成逐文件链接。
- **文件映射**适合与 Home Manager 生成文件、插件或本地状态共享的目录。
- Pi 的旧映射默认链接 `settings.json`、`models.json`、`hud-footer.json` 和 `extensions`、`system-prompts`、`shepherdr` 三个目录。主机启用 `dotfiles.pi` 后，`settings.json` 改为本机普通文件，`models.json` 链接到所选 profile，`shepherdr` 链接到本机渲染目录。两种模式都不管理 `pi-stamp.json`，因为 pi-stamp 0.53.0 拒绝将配置文件软链接；需要自定义时通过 `/stamp` 创建本机普通文件。
- 每个目标只保留一个配置所有者，避免软链接映射与 `programs.*` 同时生成同一文件。
- 本机特有配置优先使用软件原生的 include、配置片段或覆盖机制，独立于共享配置保存；确认加载顺序和优先级。
- 缓存、登录凭据、运行状态和安装产物不应作为公共配置同步。目录链接下的软件写入也会进入工作区，需要配合 `.gitignore` 和提交前审查。
- 密钥使用 sops-nix 加密管理，不将明文凭据提交到 dotfiles。公共用户密钥放在 `secrets/common.yaml`；当前 Mac 的 `dotfiles.pi.ntfy` 从运行时密钥生成 `~/.pi/agent/ntfy.json`，详见 [公共用户密钥与 Pi ntfy](common-user-secrets.md)。

## devbox uv 加密配置

devbox 的完整 `uv.toml` 已迁入独立的 `secrets/devbox-uv.yaml`，运行时解密后通过单文件链接提供；不再使用 `dotfiles/.config/uv` 的整目录映射。首次激活须先处理旧目录链接，详见 [devbox uv 加密与迁移](devbox-uv.md)。`dotfiles/.config/uv/uv.toml` 保留原有公共配置，其他主机继续使用原来的整目录映射；仅 devbox 覆盖为 SOPS 配置，不删除或替换公共文件。

## Pi 模型 profile 和本机设置

`dotfiles/.pi/agent/settings.shared.json` 是公共基线；主题、工具、软件包等在这里维护。`dotfiles/.pi/agent/model-profiles/<profile>.json` 是完整的 Pi 模型目录，不是 Pi 会自动合并的片段。按模型和端点组合命名，新增或修改某个目录时，按需更新包含同一 provider 的其他 profile。

在主机的 Home Manager `user.nix` 中选择 profile 和启动模型，例如：

```nix
dotfiles.pi = {
  enable = true;
  modelProfile = "newapi";
  defaultProvider = "newapi";
  defaultModel = "gpt-6.2-sol";
  workerModel = "newapi/ds-v4-flash";
  enabledModels = [ "newapi/**" ];
};
```

当前配置：`gkzhb-MBP` 使用 `magpie`，启动和轮换范围只包含 Magpie 模型；`zhb-nixos` 和 `home-nixos` 使用 `newapi`，默认模型为 `gpt-6.2-sol`，其中 `home-nixos` 还保留原有 `magpie/**` 轮换范围；`devbox` 按本机配置使用 `byte` profile，默认 `byte/gpt-6.1-sol`，保留 `newapi/**`、`magpie/**`、`byte/**` 的轮换范围。`byte` profile 使用 `https://llm.byte.gkzhb.top/v1`，凭据仅引用环境变量 `$BYTE_NEWAPI_API_KEY`，模型能力和 session affinity 设置沿用本机 `models.json`。请确认目标机能访问 profile 中的端点并有对应凭据。`enabledModels` 为空表示不限制范围；非空时应包含默认模型，否则 Pi 可能选择范围内的其他模型。模型 profile 只控制 `models.json`，不影响共享扩展（例如 `magpie.ts`）自行注册的 provider。

**首次迁移**（以下 Shell 命令用 Bash 或 sh 执行）：

1. 停止 Pi 或退出会写设置的会话。在激活前备份两个 JSON 的**实际内容**；如果文件不存在，跳过该文件。不需要解除或重建其他 Pi 链接。

   ```sh
   backup="$(mktemp -d "$HOME/.pi-config-backup.XXXXXX")"
   chmod 700 "$backup"
   for f in settings.json models.json; do
     if [ -f "$HOME/.pi/agent/$f" ]; then
       cp -L "$HOME/.pi/agent/$f" "$backup/$f"
     fi
   done
   printf 'Pi backup: %s\n' "$backup"
   ```

2. 先提交/分发 **dotfiles 仓库**里的新基线和 profile，再更新目标机的 checkout（`just update-dotfiles`）。在 **nix-config 仓库**中，确保 `scripts/pi-sync-settings.py` 已被 Git 跟踪，flake 才能看到它。保留旧的 `settings.json`/`models.json` 源文件供尚未迁移的主机使用；不要继续在那里维护已迁移的配置。若目标原来是 Home Manager 管理的链接，直接激活即可；如果 `models.json` 是手工管理的普通文件或链接，先备份移走，避免目标冲突。
3. 使用对应的 `just build-darwin` / `just build-devbox` / `sudo just build-zhb` / `sudo just build-nixos home-nixos` 激活新 Nix 配置，无需再手动同步。Home Manager 会先检查 JSON，确认旧 `settings.json` 链接是否属于上一代，再移除该链接并以旧内容为基础生成本机文件。已有普通文件会直接参与合并。若设置路径是手工链接，先备份实际内容，再把链接移开并用备份恢复为普通文件；激活会拒绝沿手工链接写入。
4. 验证 `test -f ~/.pi/agent/settings.json && test ! -L ~/.pi/agent/settings.json`、`realpath ~/.pi/agent/models.json`；在非项目目录新开 Pi 会话检查启动模型（恢复旧会话会使用会话记录中的模型）。

**日常同步**：每次 Home Manager **激活**都会自动同步；仅构建或 dry-run 不会写入。只改了公共基线时，也可以手动运行 `pi-sync-settings`，不必重建；修改主机默认值或 profile 后，重新激活即可。同步按「本机设置 → 公共基线 → 主机默认值」递归合并对象，同名数组整项替换；未被覆盖的本机字段保留。删除基线中的字段不会自动删除本机字段。Pi 的修改只写本机，下次激活或手动同步时会重新应用有声明的字段。不要在 Pi 正写设置时激活或同步。凭据、会话、已安装的包和扩展运行状态仍不纳入此同步。该机制只针对默认的 `~/.pi/agent`，不管理其他 `PI_CODING_AGENT_DIR`。

**回到旧映射**：备份移走本机普通 `settings.json`，然后禁用主机的 `dotfiles.pi` 并重新激活。`shepherdr` 会重新链接到 checkout；`.shepherdr-rendered` 不会自动删除。不要把备份写回仍指向 checkout 的路径。

## Shepherdr 主机模型

激活时，`pi-sync-shepherdr` 读取 checkout 中 `dotfiles/.pi/agent/shepherdr/profiles/{general,reviewer,explorer}/profile.json`，渲染三份完整的本机 profile。只覆盖 `model`；其余字段（包括 `thinking`、`blocking` 和 `share_context`）保留。`prompt` 和 `prepare` 引用须指向模板目录中的同级文件，并以链接继续读取 checkout 内容。只渲染这三个 profile；模板原有 `model` 仅供没有启用 `dotfiles.pi` 的旧映射使用。

| 主机 | `general` / `reviewer` | `explorer` |
| --- | --- | --- |
| `gkzhb-MBP` | `magpie/auto/gpt-6.1-sol` | `magpie/auto/gpt-6.1-sol`（默认回退） |
| `devbox` | `byte/gpt-6.1-sol` | `byte/ds-v4-flash` |
| `zhb-nixos` / `home-nixos` | `newapi/gpt-6.2-sol` | `newapi/ds-v4-flash` |

- `general` 和 `reviewer` 使用 Nix 声明的 `defaultProvider/defaultModel`，不会跟随父会话当前模型或 Pi 中临时保存的默认值。只有 `explorer` 使用 `workerModel`；不配置时它也使用 Nix 默认。激活前会检查这些完整模型 ID 是否存在于所选模型目录中。
- 首次激活会把 Home Manager 管理的 `~/.pi/agent/shepherdr` 链接从 checkout 切换到 `~/.pi/agent/.shepherdr-rendered`；不改写 checkout，也不导入旧目录里的本机状态或自定义 profile。若原链接或目录是手工管理的，先备份移走，避免冲突。仅构建或 dry-run 不会渲染。
- 修改主机模型后重新激活；只改共享 `profile.json` 可运行 `pi-sync-shepherdr`，不必重建。不要直接编辑渲染产物。可以用 `realpath ~/.pi/agent/shepherdr` 和 `jq -r .model ~/.pi/agent/shepherdr/profiles/*/profile.json` 检查结果。
- 此方案按**控制端**主机渲染。Shepherdr 远程 `spawn` 仍会把控制端 profile 的显式模型传给目标机；两端模型目录不兼容时，不要用这些 profile 跨主机启动。

## Fish worktree 导航

| 长名称 | 快速别名 | 作用 |
| --- | --- | --- |
| `worktree-cd` | `wtc` | 用 Television 选择当前仓库 worktree，只改变当前 shell 目录 |
| `worktree-session [仓库目录]` | `wts [仓库目录]` | 选择已有 worktree，复用或创建对应的 tuios session |

记忆方式：`wt` = worktree，`c` = cd，`s` = session。

- 长名称是真实函数，分别定义在 `functions/worktree-cd.fish` 和 `functions/worktree-session.fish`；`conf.d/z-aliases.fish` 沿自身软链接解析 checkout 路径，加载这两个函数并定义 `wtc`、`wts` 短别名，不保留 `tv-worktree`、`tvn`、`tvw` 兼容入口。
- `worktree-session` 默认当前仓库，也可指定仓库目录；按完整路径复用 tuios session，没有则创建。在 tuios 内切换客户端，在外部 attach，不改变当前 shell 目录，不创建/删除 Git worktree。`ta` 不变。
- 两个函数仍逐文件映射，下次激活 Home Manager 时会更新重命名后的链接；辅助脚本随 `tuios` 整目录映射。在现有 alias 配置已链接到 checkout 的主机上，无需先重建，新开 fish 即可使用。已有 shell 执行 `source ~/nix-config/dotfiles/.config/fish/conf.d/z-aliases.fish`，会同时替换缓存的 `worktree-session → tvn` 旧 alias 和刷新短别名；不要只执行 `alias wts=worktree-session`。Home Manager 不管理本机单独创建的 `tvw.fish`，如仍存在需自行清理。

完整语义与隔离测试见 `dotfiles/.config/tuios/worktree-session.md`。

## 首次迁移与激活

1. 备份现有配置，比较差异，将需要保留的内容合并到 `dotfiles/`，不要盲目覆盖。
2. 将冲突的原文件或目录移到仓库外的备份位置；模块不会自动清理这些冲突。
3. 确认新增 Nix 文件已被外层 Git 跟踪，且所有映射来源存在。
4. 使用对应主机的构建入口激活，参见 [README](../README.md#building)。这些入口会构建并激活配置，不只是创建 dotfiles 链接。
5. 用 `realpath <配置路径>` 检查最终来源是否位于本地工作区。

迁移原路径后、激活之前，软件可能暂时无法读取配置，应缩短这一间隔并保留可恢复的备份。

`hud-footer.json` 已纳入映射。若 HOME 中仍是普通文件，激活前先比较它与 `dotfiles/.pi/agent/hud-footer.json`，将普通文件备份移走后再激活；模块不会强制覆盖。pi-hud-footer 0.8.0 支持经软链接读取和保存配置，菜单修改也会写入 dotfiles 工作区。

## home-nixos 首次迁移

本机通过 `hosts/home-nixos/user.nix` 接入，保留原有 Home Manager 服务和 `stateVersion`。若已从 `~/.dotfiles` 准备好 `~/nix-config/dotfiles/`，先确认其中保留了所需本机配置，再激活；不要用较旧的远端副本替换这个工作区。Neovim lockfile、Yazi 插件和本机 Pi 扩展若需随链接继续使用，应复制到对应 checkout 路径并使用 `.git/info/exclude` 忽略。CoC 仅链接 `ultisnips`，Fish 仅链接已声明的片段；其他本机文件留在 HOME。

首次激活前退出 Pi 并按上文备份 `settings.json` 和 `models.json`。已有普通文件或目录会保留为同路径的 `*.before-home-manager`，不会覆盖已有备份；有冲突的手工链接则应先检查并备份。激活后以服务状态和实际链接为准：

```sh
sudo just build-nixos home-nixos
systemctl status home-manager-zhb.service
realpath ~/.config/nvim ~/.config/coc/ultisnips ~/.pi/agent/models.json
test -f ~/.pi/agent/settings.json && test ! -L ~/.pi/agent/settings.json
fish -ic 'functions cfg; functions dv'
```

确认激活成功、目标已指向 checkout 后，可逐项比较并删除内容相同的 `*.before-home-manager` 副本。例如用 `diff -qr ~/.config/coc/ultisnips.before-home-manager ~/.config/coc/ultisnips/` 比较目录；不同的副本先保留。不要删除仍在使用的原路径或 Pi 的可写 `settings.json`。

旧裸仓库继续保留用于恢复，不再用它直接管理 HOME。若首次从裸仓库本地克隆，GitHub 远端待首次 `just update-dotfiles` 获取；它只允许快进，不会覆盖本地独有提交。

## zhb-nixos 首次迁移

这台主机使用 `hosts/zhb-nixos/user.nix`，通过 NixOS 集成 Home Manager。日常激活入口为：

```sh
sudo just build-zhb
systemctl status home-manager-zhb.service
journalctl -u home-manager-zhb.service -b --no-pager
realpath ~/.config/nvim ~/.pi/agent/models.json
fish -ic 'functions cfg; functions dv'
```

只有 Home Manager 服务成功且软链接最终指向 `~/nix-config/dotfiles/`，才算链接迁移完成；同时确认 Pi 的本机 `settings.json` 是普通文件。首次激活会将冲突的普通文件或目录保留为同路径的 `*.before-home-manager`；如果备份已存在会拒绝覆盖，先检查并另行归档，不要直接删除。NixOS 构建或其他服务失败时也应检查 Home Manager 是否已运行，不要假定激活是事务性的。

迁移准备阶段保留 HOME 原路径不动，并在 `~/.local/state/dotfiles-migration/<时间>/` 保存选定配置及旧 `~/.dotfiles` 元数据的归档和清单。`dotfiles/` 从旧库本地克隆，origin 仍为 GitHub；本机的 Kitty 附加配置、Neovim lockfile、Yazi 插件及 Pi 本地扩展/提示词已复制到新工作区，并仅在 `.git/info/exclude` 中忽略。后续新增本地配置仍需遵守提交前审查原则。

CoC 在本机只映射 `coc/ultisnips`，安装扩展及运行状态继续留在 `~/.config/coc/`。Fish 仍按文件映射，本机 `*.local.fish`、`fish_variables` 和插件保持原位；Pi 的登录凭据、会话、npm 包、skills 及 `pi-stamp.json` 不迁移。

旧 `~/.dotfiles` 暂留作恢复，不要再用旧的 `git --git-dir=~/.dotfiles --work-tree=~` 工作流提交：它会把 Home Manager 链接误认为配置内容变更。激活后开启新 Fish，`cfg`/`dv` 会指向新工作区；激活前可显式使用 `git -C ~/nix-config/dotfiles`。

若要恢复旧方案，先从 NixOS 配置禁用本主机的 dotfiles 接入并重新激活，确认不再由 Home Manager 管理目标，再按清单逐一恢复对应备份；不要将归档直接解压覆盖仍被管理的链接，也不要仅回滚 NixOS generation 就认为所有 HOME 备份会自动还原。

## gkzhb-vps（netgkzhb）首次迁移

通过现有 System Manager 的 `home-manager-zhb.service` 接管，不另开 standalone Home Manager，沿用原有 profile 和 Magpie 用户服务。用旧 `~/.dotfiles` 本地克隆出 `~/nix-config/dotfiles/`，保留远端，再把各映射目标的在用版本合并进工作区；不要用远端副本覆盖本地修改。Neovim 的 lockfile、Yazi 插件和本机 Pi 扩展随目录链接保留，继续由 dotfiles 的现有忽略规则排除。

Fish 按文件迁移，插件与本机片段留在原路径；CoC 只链接 `ultisnips`。Pi 的 `settings.json`、`models.json`、凭据和会话留在本机，不启用 profile 同步。VPS 不启用 `tvn.fish` 映射；`hud-footer.json` 由 Home Manager 链接到 checkout，与插件的 npm 安装分开管理。

```sh
just build-vps
systemctl status home-manager-zhb.service
systemctl --user is-active magpie.service
realpath ~/.config/nvim ~/.config/coc/ultisnips ~/.pi/agent/extensions
fish -ic 'functions cfg; functions dv'
```

`*.before-home-manager` 是激活时在原路径旁保留的文件和目录备份。不要将备份覆盖到仍由 Home Manager 管理的链接上；如需恢复，先禁用该主机的 dotfiles 接入并重新激活，再恢复原文件。旧 `~/.dotfiles` 暂留作恢复，不再用它直接提交 HOME 的内容。

## 日常维护与验证

已有映射中的配置内容可以直接在工作区或软件配置路径编辑，无需 Nix rebuild；软件是否需要 reload/restart 取决于其自身。新增映射或改变工作区路径后，需要重新激活。

```sh
git -C dotfiles status
git -C dotfiles diff
```

提交前确认没有敏感信息或无关运行数据。仅做模块求值验证、不激活系统：

```sh
nix eval --accept-flake-config --impure --json --file scripts/tests/test-dotfiles.nix
nix eval --accept-flake-config --impure --json --file scripts/tests/test-vps-dotfiles.nix
```

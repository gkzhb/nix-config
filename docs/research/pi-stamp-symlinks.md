# pi-stamp 配置软链接兼容性

## 结论

本机安装的 `@narumitw/pi-stamp` **0.53.0** 主动拒绝配置文件软链接，包括 Home Manager 的 out-of-store 链接。源文件 JSON 有效且可读；问题不是链接层数或 Nix store 权限。分析未改动插件、HOME、dotfiles 或 Nix 配置。

## 后续处理（用户授权删除）

已删除 HOME 下 `pi-stamp.json` 链接及 dotfiles 源文件，并从共享 Home Manager 默认映射中移除。本次删除操作未修改插件包列表或安装目录，未创建替代配置。检查时发现插件已被其他操作移除，保持该状态；若以后重新安装，不配置该文件时插件使用默认设置，通过 `/stamp` 可创建本机普通配置文件。未激活系统，旧 Home Manager generation 仍需后续构建激活更新；不要回滚到仍要求该源文件的旧配置。删除后的 `scripts/tests/test-dotfiles.nix` 求值 28/28 通过，确认 Darwin/Linux/devbox 的映射、home.file 和来源检查均不包含 pi-stamp.json；activation derivation 求值成功，未构建激活。以下测试与建议记录的是删除前的兼容性分析。

## 代码证据

包位置：`~/.pi/agent/npm/node_modules/@narumitw/pi-stamp/`，实际入口为 `dist/index.ts`。

- `src/settings.ts:327–344`：`readSettingsDocument` 使用 `O_RDONLY | O_NONBLOCK | O_NOFOLLOW` 打开配置，并通过 `lstat(path).isSymbolicLink()` 显式拒绝软链接，错误文本为 `symbolic links are not accepted`。
- `dist/index.ts:268–287`：生成的运行代码保留相同逻辑。macOS 上在 `open` 时就因 `O_NOFOLLOW` 返回 `ELOOP`；错误措辞不代表实际存在循环。
- `src/settings.ts:247–270`：读取 invalid 后保留当前设置，设置 `canSave = false`；新 runtime 初始为默认设置。保存前再次读取，invalid 则拒绝更新。
- `src/stamp.ts:641–669`：session_start 加载配置，有 UI 时通知 warning。
- `src/menu.ts:337–347`：配置无效时显示只读界面。

## 实际验证

首先通过 Jiti 调用安装包源代码 `loadStampSettings`，断言真实目标与 HOME 路径均 loaded：目标 loaded，HOME invalid（ELOOP），断言退出 1，建立了精确的兼容性失败信号。

随后运行：

```sh
node .planning/check-pi-stamp-symlinks.mjs
```

该脚本只在内存中给已安装 `dist/index.ts` 导出私有测试 API；不修改包文件。临时文件在 finally 清理，真实 HOME 路径仅只读访问。10 项断言全部通过：

| 输入 / 行为 | 结果 |
| --- | --- |
| 插件默认配置路径 | 正确指向 HOME 下 pi-stamp.json |
| 真实 dotfiles 文件 | loaded |
| 同内容普通文件副本 | loaded，同样的设置 |
| 单层软链接 | invalid / ELOOP |
| 两层软链接 | invalid / ELOOP |
| 真实 Home Manager 链接 | invalid / ELOOP |
| 新 runtime reload HOME | 默认设置，canSave=false |
| 临时软链接 update | 拒绝，链接及源内容保持不变 |
| 已加载 runtime 的路径变为软链接 | 保留上次有效设置，canSave=false |
| 真实 HOME 链接 inode、最终目标、内容 SHA-256 | 测试前后不变 |

新 runtime 因此不会采用文件中的 `responseTiming: detailed`、`assistantMetadata: compact`、`showOutputThroughput: true`、`showTimeSinceUser: true`，而使用对应默认 off/false 等值。这不代表插件未加载，基本时间戳仍可出现。

## 处理建议（未执行）

最稳妥是停止让 Home Manager 管理此文件，并保留 HOME 下可写的普通文件。在已启用 dotfiles 的 host 中可以覆盖：

```nix
dotfiles.homeLinks.".pi/agent/pi-stamp.json" = lib.mkForce null;
```

若两个 host 都要排除，可从共享模块的 piEntries 移除，并同步回归测试。取消映射本身不会自动把内容复制为普通文件；需要备份、取消管理、将 dotfiles 内容复制到 HOME 普通文件，并在 Pi 中 /reload。激活前后应确认链接生命周期和来源保留，避免丢失配置。

不要改用 `home.file.<name>.text`：Home Manager 通常仍将 HOME 文件链接到 store，无法满足本插件要求。

若必须实时链接，应给插件增加明确的软链接支持，并同时处理读取校验和原子保存目标；仅去掉 O_NOFOLLOW 仍会被 lstat 拒绝，仅改读取又可能因 rename 替换链接而破坏映射。直接修改 npm 安装目录的补丁会被更新覆盖，不推荐作为长期方案。

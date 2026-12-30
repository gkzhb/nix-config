# 在 Winc 中打开 Pi Roam 会话的工作目录

**结论：同一台桌面设备上，网页端优先使用 `winc://file/绝对路径`，本机脚本直接传目录给 `winc`。** 不需要先生成 `.winc-project` 文件。URL 交给浏览器所在设备的系统处理，不会在 Pi 服务端或 session 的远端机器上启动 Winc。

## Winc：URL 与目录参数

- **URL**：例如 `winc://file/Users/me/My%20Project`，即 `winc://file` **直接拼**编码后的绝对路径（保留 `/`，逐段做 UTF-8 percent-encoding）。不是 `winc://file//Users/…`；解析器拒绝双分隔符前缀的网络路径。文件可加 `:行[:列]`（如 `winc://file/Users/me/Project/main.rs:12:5`）或 `#L10-L20`；查询参数被忽略，不能用来选窗口。没有单独的 `winc://open` 或 `winc://folder` 路由。[v0.3.978 解析器](https://github.com/DEEIX-AI/Winc/blob/v0.3.978/crates/winc-app/src/cli.rs#L306-L352) · [上游测试](https://github.com/DEEIX-AI/Winc/blob/v0.3.978/crates/winc-app/src/cli/tests.rs#L76-L117)。[v0.4.0 release](https://github.com/DEEIX-AI/Winc/releases/tag/v0.4.0) 的[解析器](https://github.com/DEEIX-AI/Winc/blob/v0.4.0/crates/winc-app/src/cli.rs#L316-L349) 保持同样的本机目录格式，并显式拒绝远端虚拟路径。
- **CLI**：`winc "$folder"` 或在目录内运行 `winc .`。`winc -a "$folder"` 是把目录加到当前项目，不是普通打开；`--new-instance` 跳过向现有实例转交，不必用于日常打开。[官方 CLI 用法](https://github.com/DEEIX-AI/Winc/blob/v0.3.978/README.md#L112-L125) · [实例转交](https://github.com/DEEIX-AI/Winc/blob/v0.3.978/crates/winc-app/src/lib.rs#L204-L243) · [冷启动打开目录](https://github.com/DEEIX-AI/Winc/blob/v0.3.978/crates/winc-app/src/lib.rs#L562-L608)。运行中的实例收到目录后，优先使用已打开该目录的窗口，其次用空白窗口，否则新建窗口；系统“打开”事件也走这套逻辑。[事件分发与窗口选择](https://github.com/DEEIX-AI/Winc/blob/v0.3.978/crates/winc-app/src/winc.rs#L1070-L1118) · [目录窗口选择](https://github.com/DEEIX-AI/Winc/blob/v0.3.978/crates/winc-app/src/winc.rs#L1149-L1205)。

## macOS 与 Linux

- **本机 macOS**：只读检查 `/Applications/winc.app/Contents/Info.plist`：版本 `0.3.978`、bundle ID `com.deeix.winc`，声明了 `winc` scheme、`public.folder` 和 `.winc-project` 文件类型。`/opt/homebrew/bin/winc` 链接到该 bundle 的 arm64 可执行文件。由本机脚本调用时，可用 `open -b com.deeix.winc "$folder"` 明确把目录交给 Winc，或用 `open 'winc://file/Users/me/My%20Project'` 走 scheme；前者是目录打开事件，不是 `open --args`。对应 `open(1)`（本机 man page）、[同版官方发布](https://github.com/DEEIX-AI/Winc/releases/tag/v0.3.978)、[plist 生成源码](https://github.com/DEEIX-AI/Winc/blob/v0.3.978/xtask/src/dmg.rs#L1217-L1253)、[macOS `application:openURLs:` 实现](https://github.com/DEEIX-AI/Winc/blob/v0.3.978/crates/winc-app/src/macos/app_menu.rs#L147-L223)。plist 证明声明，未实测 Launch Services 当前的协议绑定。
- **Linux**：官方 deb、RPM、Arch 包安装 `winc-url-handler.desktop`（`MimeType=x-scheme-handler/winc;`，`Exec=winc %u`）；主 `winc.desktop` 用 `Exec=winc %F` 接收目录。AppImage 单独运行不安装 URL handler。[deb/AppImage 构建](https://github.com/DEEIX-AI/Winc/blob/v0.3.1030/release/linux/package.sh#L17-L36) · [URL handler](https://github.com/DEEIX-AI/Winc/blob/v0.3.1030/release/linux/winc-url-handler.desktop) · [主 desktop entry](https://github.com/DEEIX-AI/Winc/blob/v0.3.1030/release/linux/winc.desktop#L1-L12) · [RPM](https://github.com/DEEIX-AI/Winc/blob/v0.3.978/release/linux/rpm/winc.spec#L39-L59) · [Arch](https://github.com/DEEIX-AI/Winc/blob/v0.3.978/release/linux/arch/PKGBUILD#L13-L23)。本仓库的 [`packages/winc.nix`](../../packages/winc.nix)（第 23–27、57–68 行）从官方 `0.3.1030` deb 复制 `usr/share`，所以应已带上 handler 文件；是否被图形会话发现、选为默认及能否从 `PATH` 找到 `winc` 是部署问题。可先在目标桌面用 `xdg-mime query default x-scheme-handler/winc` 检查；缺失时再考虑声明式配置。

## Pi Roam：先做同桌面设备的命令

1. 用 `useConversationLocation(session, undefined)` 读取**主对话**的位置；仅当状态为 `ready` 且 `chosen` 非空时，取 `chosen.folder` 和 `chosen.machine`。只对明确与浏览器同桌面、路径可访问的机器启用；不能把 Pi 服务端的“本机”视为浏览器的本机。文档：`pi:ui-extension-points` 的会话扩展点和标题栏示例。
2. 声明一个 **Open project in Winc** web command，在 web facet 用 `command(self, OpenInWinc)` 注册，在持有 session 和位置、且位于目标焦点路径上的 view 用 `useCommand(OpenInWinc, handler)` 实现。由用户点击或按键同步发起 URL 打开，测试目标浏览器是否提示/允许外部协议。`keybindings.json` 只能给已声明的 command 配键，不能单靠配置新增 URL 或 shell 动作。文档：`pi:page` → **Commands and keys**，`pi:target-api` → **Commands and keys**。
3. 按钮可贡献 `SessionParts` 的 `{ slot: "header", part, component }`，但宿主得渲染该 header：放置的 `SessionFrame` 会显示，Coding 自身的 session screen 没有这行。不要把该 header 当成普通 Coding 界面唯一的命令挂载点；应在实际目标视图验证快捷键的焦点范围。文档：`pi:ui-extension-points` → **Sessions, the transcript and the composer**；`pi:target-api` §18 → `SessionParts`。
4. **远端另做**：不要把远端 `chosen.folder` 拼成客户端本地链接。Winc 有独立的 `winc 'ssh://[user@]host[:port]/abs/path'` CLI 路径，但从 Pi machine ID 到 SSH 目标或本机挂载路径的映射不在本方案中。[Winc SSH 参数源码](https://github.com/DEEIX-AI/Winc/blob/v0.3.978/crates/winc-app/src/cli.rs#L354-L380)。

**验证边界**：本次仅检查源码、发布资产清单、bundle 与仓库配置，未启动 Winc 或改动任何配置。后续在同一桌面用含空格目录验证按钮/快捷键、Winc 冷启/已运行、以及浏览器外部协议确认；Linux 另确认实际默认 handler。

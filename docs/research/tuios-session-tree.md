# tuios 0.12.0：侧边栏 session tree 的目录与分支

## 调查范围

- 本机 `tuios --version`：0.12.0，pure-Go backend，Commit `v0.12.0`，By `nixpkgs`。
- 检查上游 tag `v0.12.0` 的源码；不把自定义 `session-switcher.py` 的算法当作内置侧边栏算法。
- 本文结论来自静态源码追踪，没有操作用户的 session、workspace 或 pane，也未在用户 session 中做动态复现。
- 仓库当前 `dotfiles/.config/tuios/config.toml:128–138` 设置了 `[appearance.sidebar] group_main = true`；运行中的配置若不同，应以运行配置为准。

## 核心结论：存在两套逻辑

| 显示对象 | 目录／项目来源 | 分支来源 | 与焦点关系 |
| --- | --- | --- | --- |
| 未参与仓库分组的普通 session 行 | daemon 记录的焦点 pane CWD 的 basename；home 本身为 `~` | 同一个 pane 的 `placeRecord.Branch()` | 直接跟随 session 的 `FocusedWindowID`，不是读取 workspace 的独立目录 |
| 仓库分组父节点及其 session 子行 | `SessionState.Worktree.Repo`，通常是主 checkout 的目录名 | `SessionState.Worktree.Branch` | 自动检测取 **第一个窗口** 的目录，而非焦点窗口；tuios 创建的 managed worktree 不随普通 `cd` 重新检测 |

所以“项目目录和分支跟 focus 的 workspace 有关”对于普通 session 行基本正确，但准确说是 **焦点 pane**；仓库分组行则是另一套规则。当前配置开启 `group_main = true`，普通 Git 主 checkout 也可进入第二套分组逻辑。

## 1. 普通 session 行的数据流

```text
Session.state.FocusedWindowID
  -> 对应 WindowState.PTYID
  -> PTY.place.place()
       Dir = dirLabel(CWD): basename(CWD)，home 为 ~
       Branch = placeRecord 缓存的分支
  -> Session.Info().Dir / Branch
  -> TUIClient.availableSessions 缓存
  -> app.sessionPlace(name)
  -> currentSessionInput / foreignSessionInput
  -> sessiontree.BuildSession
  -> sidebarSessionRow
```

依据：

- [`Session.Info`, session.go:3856–3908](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/session/session.go#L3856-L3908)：直接用 `FocusedWindowID` 查 PTY，没有从 `CurrentWorkspace` 推导目录。
- [`place` 和 `dirLabel`, session_place.go:191–195、329–350](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/session/session_place.go#L329-L350)：普通行的目录是 CWD 最后一段，**不是 Git 根目录名**。
- [`TUIClient.SessionPlace`, tuiclient.go:2296–2310](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/session/tuiclient.go#L2296-L2310)：读取 listing 缓存，没有现场读取窗口进程或 Git。
- [`app.sessionPlace`, session_labels.go:130–140](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/app/session_labels.go#L130-L140)：只有 `^session-[0-9]+$` 的自动名称允许目录替代 session 标题；自定义 identity name 保留名称，分支仍可展示。
- [`currentSessionInput / foreignSessionInput`, session_tree.go:108–173](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/app/session_tree.go#L108-L173)：当前 session 和其他 session 的 Dir/Branch 均来自同一 listing 路径。
- [`BuildSession`, sessiontree.go:368–389](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/sessiontree/sessiontree.go#L368-L389)：标题优先级 `DisplayName > Dir > Name`。

切换 workspace 通常会恢复该 workspace 的焦点窗口，因此间接改变上述目录／分支；同一个 workspace 内切换两个不同目录的 pane 也可以改变它。源码的 daemon workspace 切换路径明确从 `WorkspaceFocus[ws]` 恢复 `FocusedWindowID`：[`session_ops.go:874–894`](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/session/session_ops.go#L874-L894)。后台 session 使用 daemon 保存的焦点状态，不会遍历所有 workspace 合并项目信息。

## 2. 普通行的 CWD、分支与刷新局限

- PTY 创建时用 `cmd.Dir`，没有时用 daemon `os.Getwd()` 初始化 `placeRecord`：[`session.go:2740–2758`](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/session/session.go#L2740-L2758)。
- 本地 shell 的工作目录报告（OSC 7 等）由 VT `WorkingDirectory` callback 调用 `place.announce`，更新该记录：[`session.go:2657–2670`](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/session/session.go#L2657-L2670)。
- `setCwdPath` **仅在目录字符串变化时**清空旧分支并异步读取新分支；相同路径直接返回：[`session_place.go:144–167`](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/session/session_place.go#L144-L167)。
- `gitstate.Branch` 向上定位 `.git`，通常直接读取 HEAD：符号引用显示分支，detached HEAD 显示 7 位哈希，非仓库显示空；支持 linked worktree 的 gitdir 指针。通常不运行 `git`，reftable 是例外：[`branch.go:31–64`](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/gitstate/branch.go#L31-L64)、[`Locate`, gitstate.go:193–237](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/gitstate/gitstate.go#L193-L237)。
- 由此可见：**原目录中只执行 `git switch/checkout`，并不保证普通行立即重新读取分支**；切换焦点也只是选取另一 PTY 已有的记录，不等于重新查 Git。该普通行路径没有 HEAD 文件监视器。
- 未报告 CWD 的 shell 有输出触发的进程 CWD 检查，最多每秒一次并补一个 trailing check：[`pane_cwd_check.go:34–120`](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/session/pane_cwd_check.go#L34-L120)。但此路径只比较 CWD 并 `PublishLiveFacts`，**没有写回 `placeRecord.setCwdPath`**。所以窗口 `WindowState.Cwd` 可已更新，普通 session 行的 `Dir/Branch` 却仍是启动目录的记录；不能把窗口 CWD 和 listing Dir 等同。
- 快照的进程 CWD 由 `liveCwds` 读取，另有 1 秒缓存：[`session.go:3086–3131`](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/session/session.go#L3086-L3131)。macOS 使用 gopsutil 通过 `proc_pidinfo(PROC_PIDVNODEPATHINFO)` 获取 shell 进程 CWD：[`cwd_darwin.go:11–33`](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/ptyspawn/cwd_darwin.go#L11-L33)。
- listing 变化会通知客户端刷新缓存，普通变化有 100 ms 合并等待及最短 3 秒检查间隔，不是每一帧实时查询：[`daemon_listing_push.go:10–39`](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/session/daemon_listing_push.go#L10-L39)。旧 daemon 不支持 listing push 时，客户端回退为可见侧边栏 3 秒、后台 30 秒轮询：[`update.go:803–869`](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/app/update.go#L803-L869)。

## 3. 仓库分组的独立来源

开启 `group_main = true` 时，主 checkout 的 WorktreeInfo 也进入 session tree；linked worktree 本来就可分组：[`sidebar_worktrees.go:32–49`](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/app/sidebar_worktrees.go#L32-L49)。

自动检测：

```text
ResurrectionState / dirty save
  -> 第一个 Window 的进程 CWD
  -> refreshWorktree
  -> worktree.DetectEither
  -> SessionState.Worktree {Repo, RepoRoot, Path, Branch, Main}
  -> 仓库父节点 + session 子行
```

- [`ResurrectionState`, session.go:3392–3425](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/session/session.go#L3392-L3425)：读取窗口进程 CWD，再以 `Windows[0].Cwd` 调用 `refreshWorktree`。
- [`refreshWorktree`, worktree.go:239–281](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/session/worktree.go#L239-L281)：注释说明创建窗口及 dirty save 时检测；managed record 直接返回，不随普通目录移动重新绑定。
- [`DetectEither`, worktree/worktree.go:73–137](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/worktree/worktree.go#L73-L137)：定位 Git/worktree 根，读取 HEAD；分组记录的 detached 显示形式为 `detached@<7位哈希>`。
- [`RepoName`, reftable.go:187–204](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/gitstate/reftable.go#L187-L204)：通常用主 checkout 目录名；裸仓库处理 `.git` 后缀及 `.bare` / `git` 容器目录。
- [`repoNode`, sessiontree/worktree.go:124–136](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/sessiontree/worktree.go#L124-L136)：仓库父节点标题是 `Worktree.Repo`。
- [`sidebarWorktreeLabel`, sidebar_worktrees.go:168–186](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/app/sidebar_worktrees.go#L168-L186)：未自定义名称的分组 session 子行以 `Worktree.Branch` 命名；自定义名称保留。
- [`sidebarSessionRow`, render_sidebar.go:3070–3104](https://github.com/Gaurav-Gosain/tuios/blob/v0.12.0/internal/app/render_sidebar.go#L3070-L3104)：分组 session 的分支来自 Worktree，非分组来自普通 `node.Branch`；窄行可能不显示分支，session note 可占掉分支位置。

## 与本仓库 fzf 脚本的区别

`dotfiles/.config/tuios/session-switcher.py` 现已优先使用同一 listing 的 `worktree.repo/branch` 作为项目列，对齐仓库分组元数据；无分组记录时回退到所选 pane 的 Git 信息。后置 pane 目录／分支列仍使用当前源 pane／焦点 pane 的 `list-windows --all` CWD，每次打开调用 `git -C ...` 实时查询。脚本不模仿分组开关、布局、命名或顺序；具体语义见 `dotfiles/.config/tuios/session-switcher.md`。

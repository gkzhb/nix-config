# Devbox Home Manager 用户服务链接迁移

## 原因

旧的 `just deploy-itsaplan` / `just deploy-pi-roam` 把用户 unit 链接到定向部署 profile 或手工 independent-units 目录。Home Manager 只把直接指向 `*-home-manager-files/…` 的链接识别为自己管理。其备份选项仅对普通文件有效，不能自动接管不同内容的外部软链接，因此激活在 `checkLinkTargets` 阶段报 `would be clobbered`。

差异包括已经部署的 HTTPS URL、字段顺序和描述；不能通过删除整个 systemd 目录或 `force=true` 全局覆盖解决。

## 修复与备份

`scripts/migrate-scoped-user-units.py` 只处理已知 Itsaplan、PostgreSQL、RustFS、Roam 服务/target 及相应的 `default.target.wants` 链接。它检查链接来源必须是已知 profile/independent-units，未知来源会停止；普通文件留给 Home Manager 的备份机制处理。

先指定待激活 Home Manager generation 进行预览：

```sh
python3 scripts/migrate-scoped-user-units.py /nix/store/<generation>-home-manager-generation
```

确认后执行：

```sh
python3 scripts/migrate-scoped-user-units.py /nix/store/<generation>-home-manager-generation --apply
sudo systemctl restart home-manager-zhanghaibin.zhb.service
just check-home-manager zhanghaibin.zhb
```

需从当前系统 `systemctl show home-manager-zhanghaibin.zhb.service -p ExecStart` 确认 generation，不要复制旧的 Nix store hash。执行迁移本身不启动服务，但随后的 Home Manager 激活可能停止/启动已变更服务，需安排中断窗口。

迁移在 `~/.local/state/home-manager/unit-migration-backups/<时间>-<随机后缀>/` 保存每个旧链接的 `.link`、当时解析出的 `.content` 和 manifest；目录 `0700`、内容 `0600`。原服务定义文件、数据库目录及应用数据不删除。恢复应按 manifest 逐项确认；不要对目录整体覆盖。

2026-12-24 已迁移 16 个旧链接，冲突检查从失败变为通过。随后仅重试系统级 Home Manager 服务（没有整机 switch），结果 `active/exited`、`Result=success`、退出码 0；原有运行中的用户服务全部恢复，用户 systemd 无失败服务，Roam HTTPS 200，Itsaplan HTTPS 307。ntfy 普通文件由 Home Manager 备份并改为运行时 secret 链接。

## 防止复发

现在定向部署 derivation 中 `units/` / `wants/` 都链接到真正的 Home Manager home-files，部署脚本也写入这一直接目标，而不是 profile 路径。`systemctl enable` 可能将 wants 链接规范化为最终 store unit 路径，所以部署后会恢复 HM 可识别的 wants 目标。

定向部署仍只管理对应服务，不执行整机 switch。迁移工具对未知链接不会覆盖；不要把它当作任意 dotfiles 冲突清理器。

回归测试（无真实 HOME 或服务操作）：

```sh
just test-home-manager-unit-migration
just test-pi-roam-service
just test-itsaplan-service
```

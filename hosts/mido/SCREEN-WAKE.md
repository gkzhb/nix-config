# mido：用音量键点亮 Phosh 屏幕

熄屏（手机未挂起）时，短按音量加或减即可亮屏，不解除锁屏。监听不独占按键，因此 Phosh 仍可照常调节音量（用于亮屏的那一按也可能调整音量）。不修改自动休眠策略，也不模拟电源键。

这台 Redmi Note 4X 当前的内核没有给音量键或触屏暴露系统挂起唤醒开关；本方案不提供双击亮屏或系统挂起唤醒。

## 安装

这是 postmarketOS 本机配置，不需要 System Manager switch。在仓库根目录以桌面用户运行：

```sh
udevadm verify hosts/mido/udev/72-mido-screen-wake.rules
sudo install -Dm644 hosts/mido/udev/72-mido-screen-wake.rules /etc/udev/rules.d/72-mido-screen-wake.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --action=change /dev/input/by-path/platform-gpio-keys-event /dev/input/by-path/platform-200f000.spmi-platform-200f000.spmi:pmic@0:pon@800:resin-event
sudo udevadm settle --timeout=10
install -Dm644 hosts/mido/scripts/screen-wake.py ~/.local/libexec/mido-screen-wake.py
install -Dm644 hosts/mido/systemd/user/mido-screen-wake.service ~/.config/systemd/user/mido-screen-wake.service
systemctl --user daemon-reload
systemctl --user enable --now mido-screen-wake.service
```

等待普通熄屏后分别按音量加和减，确认恢复的是锁屏界面。屏幕亮时按键应继续照常调节音量。排错时查看 `journalctl --user -u mido-screen-wake.service -n 30`；成功亮屏会记录一行日志。

## 回退

```sh
systemctl --user disable --now mido-screen-wake.service
rm -f ~/.config/systemd/user/mido-screen-wake.service ~/.local/libexec/mido-screen-wake.py
systemctl --user daemon-reload
sudo rm /etc/udev/rules.d/72-mido-screen-wake.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --action=change /dev/input/by-path/platform-gpio-keys-event /dev/input/by-path/platform-200f000.spmi-platform-200f000.spmi:pmic@0:pon@800:resin-event
sudo udevadm settle --timeout=10
```

如果撤销规则后现有登录仍保留 input ACL，重启以重建设备节点。

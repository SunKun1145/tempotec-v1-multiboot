# 设计说明

## 固件包格式

`.upt` 是 ISO 9660 镜像（Joliet 名字）：

```
ota_config.in
ota_v0/
  ota_update.in                  # 内核与 rootfs 的大小/MD5
  ota_v0.ok
  ota_md5_xImage.<md5>           # 内核分片清单
  ota_md5_rootfs.squashfs.<md5>  # rootfs 分片清单
  xImage.0000.<md5> ...          # 内核分片
  rootfs.squashfs.0000.<md5> ... # rootfs 分片
```

分片是链式的：第 0 片用整个镜像的 MD5 命名，第 N 片用第 N-1 片的 MD5 命名；
清单文件按顺序列出每片的 MD5。rootfs 为 LZO、128K 块的 squashfs。

## 启动钩子

`/etc/init.d/S92_03_start_music_player` 会后台执行 `/usr/bin/hiby_player.sh`，
钩子就在这里。它运行在 BusyBox init 的子进程里，所以：

- 可以 `chroot` 到另一套 rootfs 并前台运行它的播放器
- 播放器退出后回到脚本，可以清理挂载并回退原厂播放器
- 根文件系统是只读 squashfs，**挂载点必须放在 tmpfs 上**（`/tmp`），否则
  `mkdir` 会失败

## 为什么用 chroot 而不是 pivot_root

`pivot_root` 需要把当前 root 换成新 root，会让 BusyBox init 和已有服务失去根目录；
`chroot` 只需要绑定 `/proc` `/sys` `/dev` 等，失败时容易回退。

## 按键菜单

- 按键是 ADC 键盘（`keyboard_adc.ko`），通过 evdev 上报
- 事件结构 16 字节：type 在偏移 8，code 在 10，value 在 12
- 用 `dd` 把事件抓到文件，再用 1 字节的参考文件 + `cmp` 判断类型/键码/按下
  （不依赖 od/hexdump/awk，固件里没有这些工具）
- 音量加 = 115，音量减 = 114

### 系统内返回菜单

钩子在后台启动一个监听进程（`watch_combo`），它只读键盘的 evdev 事件：

- 记录音量加（115）和音量减（114）的按下/松开状态
- 两个键**同时处于按下状态**时，记录日志、`sync`、`reboot`
- 重启后钩子重新显示启动菜单

evdev 是广播的，监听进程不会抢走播放器的按键。

### 按键卡顿的修复

早期版本用 `dd` 把 3 秒内的事件全部写进文件，再逐条解析。按一次键会带来自动重复
事件，文件很快变大，而每条记录都要调用几次 `dd`，在 V1 上会慢到像卡死。

现在改成**每次只读一条事件**（`busybox timeout 1 dd ... count=1`），解析后如果
是音量键就立刻决定，不再堆积。

## 看门狗

Sonix 播放器后台启动，`sleep 15` 后检查进程是否还在：

- 在：`wait` 等它退出
- 不在：清理挂载，继续启动原厂播放器

## 已知未完成

- 按键事件在开机阶段可能被驱动吞掉（没有常驻读者），需要更早启动监听
- Sonix 的服务（dbus、Wi-Fi）没有在 chroot 里拉起，联网功能可能缺失
- 中文翻译尚未覆盖 Jellyfin/Subsonic、Tape Deck、宠物等页面

# TempoTec Variations V1 — 多启动（原版 + Sonix + Rockbox）

> ⚠️ **非官方实验项目。** 修改固件、刷机都有风险；刷坏后需要用官方 `v1.upt` 恢复
> （关机，按住 **电源 + 音量加**，进入内置升级器）。请先备份官方固件。
> 本项目与 TempoTec、HiBy、Sonix 作者均无隶属关系。

**状态：已在 TempoTec V1（官方 V1.3）实机验证——启动菜单、音量键选择、原版与
Sonix 均可正常启动。**

**下载：** [Releases](https://github.com/SunKun1145/tempotec-v1-multiboot/releases)
提供预构建的 `v1-multiboot.upt` 和 Sonix 用的 `Chinese.ini`。

在官方 V1.3 固件上加一个启动钩子：**原厂系统保持不动**，开机时可以从 TF 卡上的
squashfs 启动另一套系统（[Sonix Player](https://github.com/mr-f0xx/sonix-player-tempotec-v1)），
失败自动回退原厂。

## 原理

```
NAND:  官方 bootloader + kernel + 原厂 rootfs（不改）
SD:    sonix/rootfs.squashfs   ← 第二套系统
       boot.txt                ← 默认启动项
       boot.log / sonix.log    ← 运行日志
```

`/usr/bin/hiby_player.sh` 被替换成启动钩子：

1. 挂载 TF 卡，读 `boot.txt`
2. 需要进 Sonix 时：loop 挂载 `sonix/rootfs.squashfs` → 绑定 `/proc` `/sys` `/dev`
   `/tmp` `/run` `/usr/data` `/mnt/sd_0` → `chroot` → 启动 `sonix_player`
3. Sonix 进程 15 秒内退出（崩溃）就清理挂载、回退原厂播放器
4. 其他情况原样启动原厂播放器

## 安装

1. 准备官方 TempoTec V1 **V1.3** 固件 `v1.upt`（本项目只在这个版本上验证过）
2. 构建（见下）得到 `v1-multiboot.upt`
3. 固件放卡根目录，用机器自带升级刷入
4. 把 Sonix 的 `rootfs.squashfs` 放到卡上 `sonix/rootfs.squashfs`
5. （可选）把 Rockbox 的 `rootfs.squashfs` 放到卡上 `rockbox/rootfs.squashfs`
5. 卡根目录按需创建 `boot.txt`（内容 `sonix` 或 `stock`）

## 切换

开机进入选择菜单（约 3 秒）：

| 操作 | 结果 |
|---|---|
| 音量 + | 原版系统 |
| 音量 − | Sonix |
| 播放键 | Rockbox（实验） |
| 不按 | 按 `boot.txt`（没有文件就是原版） |

也可以只改 `boot.txt`：`sonix` 进 Sonix，`stock` 或删掉进原版。

**在系统内切换：** 同时按住 **音量 +** 和 **音量 −**，设备会重启并回到启动菜单，
不需要再改文件或拔卡。（需要卡上有 `sonix/rootfs.squashfs`）

> 注意：V1 的按键是 ADC 键盘，内核只在有程序读 `/dev/input` 时才上报事件，
> 所以要在**菜单出现后再按**，不要在开机前按住。

## 恢复

- **内置升级器**：关机，按住 **电源 + 音量加**，用官方 `v1.upt` 刷回
- **拔卡即原版**：卡不在时钩子读不到 `boot.txt`，直接进原厂
- 黑屏卡住：长按关机 → 取卡 → 删掉 `boot.txt` → 开机

## Sonix 简体中文

`sonix/language/Chinese.ini` 是一份简体中文语言文件，覆盖 **1441 / 2039** 条词条，
其余暂时用英文原文兜底（不会露出 key 标签）。已在 V1 上验证可以正常显示。

用法：把它放进 Sonix rootfs 的 `usr/resource/sonix/language/`，重新打包 squashfs；
进入 Sonix 后在 设置 → 系统 → 语言 里选择「简体中文」。

> 部分译文来自 [VangerXiao/sonix-player](https://github.com/VangerXiao/sonix-player)
> 的中文语言文件（GPLv3），其余为本项目补充，欢迎校对和继续翻译。

## 构建

需要 `squashfs-tools`、`genisoimage`（或 `mkisofs`）、`python3`。

```sh
./tools/build.sh /path/to/official_v1.upt /path/to/v1-multiboot.upt
```

`tools/repack.py` 会解开官方 ISO、还原本 rootfs、执行 `boot/patch.sh`、重打
squashfs、重建分片和 MD5 链、再用 `mkisofs -J -r` 生成新的 `.upt`。

## 已知限制

- 只在 TempoTec V1 + 官方 V1.3 上测试；其他机型/版本不要刷
- 菜单显示约 3 秒，需要在**菜单出现之后**按音量键（开机前就按住可能读不到事件）
- Sonix 的 dbus/Wi-Fi/蓝牙服务没有随 chroot 启动，联网功能可能不可用（未验证）
- Sonix 里的中文翻译尚未完成，部分页面仍是英文
- 两套系统共用同一个 UBIFS 用户分区（`/usr/data`），设置可能互相影响

## 致谢

- [Sonix Player](https://github.com/Jepl4r/sonix-player) — Jepl4r / Tartarus6
- [Sonix for TempoTec V1](https://github.com/mr-f0xx/sonix-player-tempotec-v1) — mr-f0xx
- [compas-sonix-multiboot](https://github.com/VangerXiao/compas-sonix-multiboot) — 多启动思路参考
- [HiBy Mods](https://github.com/hiby-modding/hiby-mods) — OTA 固件格式文档
- [tempotec-v1-mod](https://github.com/mykbas/tempotec-v1-mod) — 早期 V1 修改包参考

## 许可证

GPL-3.0-or-later。Release 里的预构建镜像基于官方固件构建，其中厂商固件部分的版权归 TempoTec，仅供个人学习自用；仓库源码本身不包含厂商固件。Sonix 及其资源归各自作者所有。

## 启动菜单

开机时会显示选择菜单（约 3 秒）：

- **点按屏幕**上的卡片选择系统（原版 / Sonix / Rockbox）
- 或用 **音量 + / 音量 −**［因为还想试试Rockbox，所以正在适配（Rockbox 用播放键）］
- 不操作则按 `boot.txt`
- 在系统内同时按住 **音量 + 和 音量 −** 可重启回到菜单

触摸设备（cst8xx）通过 evdev 的 `ABS_Y` / `ABS_MT_POSITION_Y` 事件判断点按位置。

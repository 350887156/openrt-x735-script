# openrt-x735-script

[中文](#中文说明) | [English notes](#english-notes)

Geekworm **X735** 电源管理扩展板（安全关机 / 按键电源管理 / PWM 温控风扇）的控制脚本，
移植到 **OpenWrt / Kwrt**，并附带 LuCI 网页管理软件包 **luci-app-x735**。

上游：[geekworm-com/x735-script](https://github.com/geekworm-com/x735-script)（树莓派 OS 版本，保留在根目录）。
移植要点见 [AGENT.md](AGENT.md)。

## 支持硬件

| X735 版本 | shutdown | boot | 软关机 | 风扇 PWM | 备注 |
|---|---|---|---|---|---|
| V2.1 / V2.5 / V3.0 | GPIO5 | GPIO12 | GPIO20 | GPIO13 | 需 dtoverlay |
| V1.0 | GPIO4 | GPIO17 | GPIO18 | — | 无 PWM 风扇接口 |

树莓派 3/4/5 均可（Pi 5 的风扇 PWM 芯片是 `pwmchip2`，其余为 `pwmchip0`）。

## 中文说明

### 目录结构

```
（根目录）         上游原版：树莓派 OS + systemd + libgpiod v1 用法
openwrt-port/      手工部署版移植脚本（bash + procd + libgpiod v2，无 LuCI，参考实现）
openwrt-package/   luci-app-x735 软件包源码（推荐）
```

### 方式一：安装 luci-app-x735 软件包（推荐）

提供 LuCI 网页配置（状态监控 + 全参数设置）、UCI 配置、procd 服务。

**1. 安装依赖**（设备上）：

```sh
opkg update && opkg install bash gpiod-tools coreutils-sleep
```

**2. 打包**（本仓库，任意有 bash + python3 的系统，macOS 也可以）：

```sh
cd openwrt-package && ./build-ipk.sh
```

产出两个格式（内容相同）：

| 文件 | 适用 |
|---|---|
| `luci-app-x735_<版本>_all.ipk` | 标准 OpenWrt（ar 归档） |
| `luci-app-x735_<版本>_all.tar.ipk` | Kwrt 等魔改 opkg（gzip+tar 包装） |

**3. 启用 PWM 风扇**（V2.1/V2.5/V3.0 必做一次；V1.0 跳过）：

```sh
echo 'dtoverlay=pwm-2chan,pin2=13,func2=4' >> /boot/config.txt
reboot
```

**4. 安装**：

```sh
scp openwrt-package/luci-app-x735_<版本>_all.tar.ipk root@<设备IP>:/tmp/
ssh root@<设备IP> 'opkg install /tmp/luci-app-x735_*.tar.ipk'
```

安装后若 `ubus list | grep x735` 无输出（rpcd 重启过渡期），执行
`/etc/init.d/rpcd restart`。

**5. 使用**：

- **网页**：LuCI → 系统 → X735 电源与风扇（`/cgi-bin/luci/admin/system/x735`）
  - 状态区：CPU 温度 / 风扇占空比 / PWM 芯片 / 服务状态 / 关机引脚电平（5 秒自动刷新）
  - 设置：板型（选版本自动填引脚）、风扇曲线（`温度=占空比` 列表）、PWM 参数、
    按键阈值、服务开关；保存并应用后自动重启服务
  - 按需内置「重启服务」按钮；**不含**软关机等断电操作（出于安全考虑）
- **命令行软关机**：`x735off`（引脚取自 UCI）
- **配置文件**：`/etc/config/x735`（conffile，升级保留）：

```sh
uci show x735
uci set x735.fan.interval='10' && uci commit x735 && /etc/init.d/x735 restart
```

### 方式二：手工部署（无 LuCI 场景）

`openwrt-port/` 内是等价的手工移植脚本（两个独立 init 服务 + 脚本 + x735off），
复制到 `/etc/x735/`、`/etc/init.d/` 并 enable 即可。适合精简系统或作为二次开发参考，
日常使用建议方式一。

### 卸载

```sh
opkg remove luci-app-x735      # 自动停止并禁用服务
```

### 移植注意事项（摘录，详见 AGENT.md）

- OpenWrt 的 libgpiod 为 2.x：`gpioget --numeric -c gpiochip0 5` 语法，上游 v1 脚本不能直接用
- BusyBox 无小数 sleep、`date` 无纳秒 → 依赖 coreutils-sleep，计时用 bash `$EPOCHREALTIME`
- 无 systemd → procd 服务
- **启动电源守护前确认关机引脚空闲电平为 0**（`gpioget --numeric -c gpiochip0 5`），
  板卡版本/引脚不匹配时脚悬空读 1 会导致上电即关机
- sysupgrade 不会保留 opkg 安装的包：脚本与配置已加入 `/etc/sysupgrade.conf`，
  升级后需重装软件包并检查 `/boot/config.txt` 的 dtoverlay

## English notes

This fork ports the Geekworm X735 scripts to OpenWrt/Kwrt and adds a
**luci-app-x735** package (UCI config `x735`, procd service, LuCI page
*System → X735 Power & Fan*, zh-CN/English i18n, no dangerous power buttons).

Quick start on a standard OpenWrt box: install `bash gpiod-tools coreutils-sleep`,
run `openwrt-package/build-ipk.sh` (works on macOS/Linux without the SDK),
add `dtoverlay=pwm-2chan,pin2=13,func2=4` to `/boot/config.txt`, then
`opkg install luci-app-x735_*_all.ipk` (use the `_all.tar.ipk` variant on Kwrt,
whose patched opkg expects a tar-wrapped container).

The original upstream scripts for Raspberry Pi OS (systemd + libgpiod v1) remain
in the repository root; see the [Geekworm wiki](https://wiki.geekworm.com/X735-script)
for their usage. Porting gotchas are documented in [AGENT.md](AGENT.md).

## License

MIT © 2023 Geekworm.com, port contributions © 2026

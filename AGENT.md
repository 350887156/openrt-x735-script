# AGENT.md

本文件面向在本仓库工作的 AI agent / 自动化工具，说明项目结构、构建与部署流程、以及移植过程中踩过的坑。**任何凭据（设备 IP、SSH 密码）一律不得写入本仓库。**

## 项目概述

Geekworm X735 电源管理扩展板的控制脚本。本仓库在上游（geekworm-com/x735-script，树莓派 OS + systemd 版）基础上做了 OpenWrt/Kwrt 移植，并提供带 LuCI 网页管理界面的软件包 `luci-app-x735`。

目标硬件：X735 V2.1/V2.5/V3.0（含 PWM 风扇）与 V1.0（无风扇）；树莓派 3/4/5。

## 目录结构

```
根目录            上游原版脚本（RPi OS / systemd / libgpiod v1），不要修改
openwrt-port/     手工部署版（bash + procd + libgpiod v2），无 LuCI，历史参考
openwrt-package/  luci-app-x735 软件包源码（推荐交付物）
  Makefile        SDK/buildroot 构建入口（PKGARCH:=all）
  build-ipk.sh    无 SDK 本地打包（macOS/Linux 均可）
  htdocs/...      LuCI 视图（→ /www/luci-static/resources/view/）
  root/           文件树原样进包（etc/config、init.d、x735 脚本、rpcd ucode/acl/menu）
  po/             双语翻译（英文 msgid + zh-cn）
  tools/          po2lmo.py（po→lmo 编译）、mktar.py（干净 tar）、mkar.py（GNU 风 ar）
```

## 构建

```sh
cd openwrt-package && ./build-ipk.sh
```

依赖：bash、python3。产出两个包（内容相同、容器格式不同）：

| 产物 | 用途 |
|---|---|
| `luci-app-x735_<ver>_all.ipk` | 标准 OpenWrt（ar 归档，GNU 风格成员名） |
| `luci-app-x735_<ver>_all.tar.ipk` | **Kwrt 等魔改 opkg**（gzip+tar 包装，成员序 `debian-binary, data.tar.gz, control.tar.gz`） |

`lmo/`（编译出的翻译）与 `*.ipk` 是生成物，已被 .gitignore 排除；Makefile 走 SDK 构建前先跑一次 build-ipk.sh 生成 lmo/。

## 提交前校验清单

```sh
bash -n openwrt-package/root/etc/x735/{x735-fan,xPWR,xSoft}.sh
sh -n openwrt-package/root/etc/init.d/x735 openwrt-package/root/etc/uci-defaults/80_x735
node --check openwrt-package/htdocs/luci-static/resources/view/x735.js
python3 -m json.tool openwrt-package/root/usr/share/rpcd/acl.d/luci-app-x735.json
python3 -m json.tool openwrt-package/root/usr/share/luci/menu.d/luci-app-x735.json
```

另外：x735.js 的 `_()` msgid 与 po/zh-cn 的 msgid 必须双向一致（防文案漏译）；改 ucode 后端（x735.uc）注意 **注释只能用 `//`，`#` 仅允许首行 shebang**。

## 部署（Kwrt 设备）

```sh
scp openwrt-package/luci-app-x735_<ver>_all.tar.ipk root@<设备>:/tmp/
ssh root@<设备> 'opkg install /tmp/luci-app-x735_*.tar.ipk'
# 安装后确认 ubus 对象（rpcd 重启有 1-2 秒过渡期）：
ssh root@<设备> 'ubus list | grep x735 && ubus call luci.x735 get_status'
# 若未出现：/etc/init.d/rpcd restart
```

**安全检查（启动电源守护前必做）**：`gpioget --numeric -c gpiochip0 5` 必须空闲为 `0`。版本/引脚不匹配时该脚悬空读 1，pwr 守护会在 0.6 秒内触发关机。

PWM 风扇需在 boot 分区 config.txt 加：`dtoverlay=pwm-2chan,pin2=13,func2=4`（Pi 5 的 fan.pwmchip 用 `pwmchip2`）。

## 技术坑（改代码前必读）

1. **libgpiod 2.x CLI**：`gpioget --numeric -c gpiochip0 <pin>`、`gpioset -c gpiochip0 <pin>=1`。v1 的裸芯片号语法（`gpioset 0 20=1`）会报 "cannot find line"。
2. **BusyBox 无小数 sleep、date 无 %N**：小数 sleep 用 `/usr/libexec/sleep-coreutils`（coreutils-sleep 包，注意 Kwrt 把 coreutils 装在 libexec 而非 /usr/bin）；毫秒计时用 bash 5 的 `$EPOCHREALTIME`。
3. **Kwrt ipk 容器格式**：见上表。标准 ar 格式的包在 Kwrt 上报 "Malformed package file"。
4. **macOS 打包污染**：bsdtar 会写入 `._*` AppleDouble 与 PaxHeader，busybox tar 无法解析 → tar/ar 全部用 tools/ 下的 Python 打包器生成。
5. **rpcd ucode 插件不能回调 rpcd 自己的 ubus 对象**（自死锁，表现为方法 Request timed out）。GPIO 状态由 xPWR.sh 每次轮询写入 `/var/run/x735-pwr.state`，后端读文件。
6. **lmo 二进制格式**：SuperFastHash（init=len）、值区 4 字节对齐、索引按 key_id 升序、`val_id` 存复数形式数+1、结尾 4 字节 BE 偏移。po2lmo.py 是 luci 官方 po2lmo.c 的逐行为等价实现；译文里避免 `\n` 等转义（lmo 仅解 `\"` 与 `\\`）。
7. **ucode 整型除法会截断**：温度转浮点用 `/ 1000.0`。
8. **ucode 顶层 `return` 在 CLI 脚本模式不打印**：调试用 `sed` 把 return 换成 `print(sprintf('%J', methods.xxx.call()))`。
9. x735-fan.sh 启动瞬间可能日志报几条 echo EINVAL（sysfs 未就绪），瞬时无害，最终 PWM 状态正确。
10. Kwrt 每次服务重启打印 `procd.sh line 144: shift: shift count out of range`，全系统性的无害警告。

## UCI 模型（/etc/config/x735）

- `global`: board（v1.0/v2.1/v2.5/v3.0 预设）、gpiochip
- `power`: enabled、shutdown_pin、boot_pin、reboot_ms、poweroff_ms
- `softoff`: button_pin、hold_s
- `fan`: enabled、pwmchip、channel、freq、interval、`list bands '温度=占空比'`（取满足条件的最高档，低于最低档停转）

引脚映射：V2.1/V2.5/V3.0 = 5/12/20 + 风扇 GPIO13；V1.0 = 4/17/18 无风扇。

## 仓库纪律

- 根目录上游文件保持不动（除非同步上游）
- 新功能进 openwrt-package/；openwrt-port/ 仅作历史参考
- 禁止提交：设备凭据、ipk/lmo 生成物、.zcode/ 会话目录
- MIT License（上游 Geekworm 2023）

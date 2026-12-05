# qBittorrent EE for fnOS

将 [qBittorrent Enhanced Edition](https://github.com/c0re100/qBittorrent-Enhanced-Edition) 打包为飞牛 fnOS 原生应用（fpk）。

- 架构：x86_64
- 上游版本：5.3.1.10（fpk 版本号写作 `5.3.1-13`，修订号用于区分打包修复）
- 运行方式：内置 qBittorrent WebUI，飞牛桌面入口用浏览器新标签页打开
- 账号密码和 WebUI 端口：安装时在飞牛安装向导中设置
- 最低系统：fnOS 1.2.1200（使用 `service_port=${wizard_webui_port}` 向导端口能力；低于此版本无法安装）

## 目录

```text
qbittorrent-ee-fpk/
├── qbittorrent-ee/          # fpk 工程
├── tools/fnpack             # 本机打包工具（不提交到版本库）
├── build.sh                 # 下载上游二进制并打 fpk
├── build/                   # 下载缓存（不提交）
└── README.md
```

## 构建

需要：

- macOS / Linux
- `fnpack` 1.3.4 或更新版本
- `curl`、`unzip`
- Python 3（构建机用于本地检查；fnOS 安装向导和启动脚本也需要 python3）

```bash
# tools/ 已包含各平台 fnpack，build.sh 会自动选择
# 构建（默认上游 5.3.1.10，fpk 版本 5.3.1-13）
./build.sh

# 也可以指定 fnpack（必须是绝对路径，build.sh 会 cd 到 qbittorrent-ee/）
FNPACK_BIN="$(pwd)/tools/fnpack-linux-amd64" ./build.sh
```

产物：

```text
qbittorrent-ee_5.3.1-13_x86.fpk
```

构建脚本会：

1. 从上游 Release 下载 `qbittorrent-enhanced-nox_x86_64-linux-musl_static.zip`
2. 校验 SHA256
3. 解压并把 `qbittorrent-nox` 放入 `app/bin/`
4. 执行 `fnpack build --nosign`

这是自用包，未做官方签名。较新的 fnOS 需要在应用中心开启“手动安装”并确认安装未签名包。

## 安装

1. 打开飞牛应用中心 → 手动安装 → 选择 `qbittorrent-ee_5.3.1-13_x86.fpk`
2. 在安装向导中填写：
   - WebUI 用户名，默认 `admin`
   - WebUI 密码，8-64 位
   - 确认密码
   - WebUI 端口，默认 `8085`，可改成 1024-65535 之间未被占用的端口
3. 安装完成后从飞牛桌面点击 qBittorrent EE，会打开 `http://<NAS>:<端口>/`

如果应用中心没有手动安装入口，可在 SSH 中执行：

```bash
appcenter-cli manual-install enable

# 安装向导参数通过 env 文件传入
cat > /tmp/qbt-install.env <<'EOF'
wizard_username=admin
wizard_password=改成你的密码
wizard_password_confirm=改成你的密码
wizard_webui_port=8086
EOF
chmod 600 /tmp/qbt-install.env

appcenter-cli install-fpk qbittorrent-ee_5.3.1-13_x86.fpk --env /tmp/qbt-install.env
```

注意：`appcenter-cli install-fpk` 对已安装的应用会直接跳过，即使版本更高。
升级需要先 `appcenter-cli uninstall qbittorrent-ee`（数据会保留），再安装新包。

## 数据位置

| 内容 | 路径 |
| --- | --- |
| qBittorrent 配置、种子、fastresume | `/var/apps/qbittorrent-ee/var/qBittorrent/` |
| 下载目录 | 共享目录 `qbittorrent-ee/downloads` |
| 日志 | `/var/apps/qbittorrent-ee/var/logs/qbittorrent.log` |
| 端口记录 | `/var/apps/qbittorrent-ee/etc/webui_port` |

下载目录在安装时从 `TRIM_DATA_SHARE_PATHS` 获取；实际路径通常是 `/vol1/.../qbittorrent-ee/downloads` 这类形式。

> 实现备注：qBittorrent 的 `--profile` 会再追加一层 `qBittorrent` 目录。本包把 `$TRIM_PKGVAR` 作为 `--profile`，因此实际配置在 `/var/apps/qbittorrent-ee/var/qBittorrent/config/qBittorrent.conf`。修改 `cmd/main` 时不要再拼一层 `qBittorrent`，否则 qBittorrent 读不到配置，会回退为 `admin` + 临时密码。

## 端口

- WebUI 端口：安装向导设置，默认 8085
- BT 监听端口：固定 63219（TCP/UDP）

WebUI 端口只在安装时设置。**不要在 qBittorrent 的 WebUI 设置里改端口**，因为飞牛桌面入口使用的是安装时写入的端口；要改端口请重新安装并重新运行安装向导。

需要公网访问 BT 时，在路由器上放行 63219 的 TCP 和 UDP；WebUI 不建议直接暴露到公网。

## 升级与重置密码

- 升级：在应用中心安装新版本 fpk。升级不会覆盖 `qBittorrent.conf`，账号、密码、种子保留。
- 重置密码：卸载时保留数据后重新安装，安装向导会更新 WebUI 用户名、密码和端口，种子和下载数据保留。
- 卸载前建议备份 `/var/apps/qbittorrent-ee/var/qBittorrent/`。

## 安全说明

- qBittorrent 的 CSRF、点击劫持、Host Header 校验保持默认开启；因为采用浏览器新标签页直接访问，不需要关闭这些保护。
- WebUI 监听 `*`（IPv4 + IPv6），必须使用安装时设置的账号密码登录。
- 不要把 WebUI 端口直接映射到公网；如需外网访问，建议使用飞牛远程访问或带 HTTPS 的反向代理。

## 许可

qBittorrent Enhanced Edition 基于 qBittorrent，采用 GPLv2+ / GPLv3+（二进制分发包含 GPLv3 资源）。详见 `qbittorrent-ee/LICENSE` 和上游仓库。

- qBittorrent: https://github.com/qbittorrent/qBittorrent
- qBittorrent Enhanced Edition: https://github.com/c0re100/qBittorrent-Enhanced-Edition

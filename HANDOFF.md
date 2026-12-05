# qBittorrent EE for fnOS — 交接说明

## 当前状态（2026-12-05）

- 工程目录：`qbittorrent-ee-fpk/`
- 当前安装包：`qbittorrent-ee_5.3.1-13_x86.fpk`
- 上游版本：qBittorrent Enhanced Edition 5.3.1.10
- 目标设备：`nas`（192.168.31.228），fnOS，x86_64
- 已安装并在 NAS 上验证：WebUI 登录、配置路径、权限、停止/启动、卸载重装保留数据
- 旧版第三方 `qBittorrent 4.6.11` 已卸载，8085/63219 不再被占用

## 已修复的根因

`5.3.1-11` 及更早版本的 WebUI 登录失败（日志出现 `temporary password`）不是密码哈希问题，而是 **qBittorrent 实际读取的 profile 路径与安装脚本写入路径不一致**：

- qBittorrent 会在 `--profile` 目录下再追加一层 `qBittorrent/`
- 旧 `cmd/main` 传入 `--profile=$TRIM_PKGVAR/qBittorrent`
- 因此 qBittorrent 实际读取：
  `/var/apps/qbittorrent-ee/var/qBittorrent/qBittorrent/config/qBittorrent.conf`
- 安装脚本写入：
  `/var/apps/qbittorrent-ee/var/qBittorrent/config/qBittorrent.conf`
- qBittorrent 读不到配置，回退为默认 `admin` + 临时密码

修复方式：

- `cmd/main` 改为 `PROFILE="${TRIM_PKGVAR}"`，配置文件路径为
  `${TRIM_PKGVAR}/qBittorrent/config/qBittorrent.conf`
- 启动日志记录实际配置路径、owner、mode、用户名、是否存在密码哈希
- 启动后检测日志里的 `temporary password`，出现时写入醒目警告
- 启动前清理 `qBittorrent_new.conf`、`lockfile`、`ipc-socket`
- 启动时 `chmod 600` 配置并使用 `umask 077`，避免 qBittorrent 重写后变成 644
- 安装/升级时按 `TRIM_USERNAME/TRIM_GROUPNAME`（回退 UID/GID、目录 owner）chown，
  并用 `runuser` 校验应用用户确实可读，失败则中止安装
- 配置模板加入 `[Meta] MigrationVersion=12`
- 版本升到 `5.3.1-13`

## 已验证

在 NAS 上实际执行并确认：

- `ps` 参数为 `--profile=/vol1/@appdata/qbittorrent-ee`
- 启动日志出现：
  `Config: /vol1/@appdata/qbittorrent-ee/qBittorrent/config/qBittorrent.conf (owner=qbittorrentee:qbittorrentee, mode=600, username=EnfanaNAS, password_hash=present)`
- 日志不再出现 `temporary password`
- WebUI API 登录成功，`web_ui_port=8086`、`listen_port=63219`
- `ss` 确认 8086 和 63219 正常监听
- 应用中心停止/启动后配置和登录保持
- 卸载后重装 `5.3.1-13`，`/vol1/@appdata/qbittorrent-ee` 数据保留

## 构建

```bash
cd qbittorrent-ee-fpk
./build.sh
```

`tools/` 包含 macOS arm64/amd64、Linux x86_64/ARM64、Windows x86_64 的
`fnpack` 1.3.4，`build.sh` 会自动按当前平台选择。也可以手动指定绝对路径：

```bash
FNPACK_BIN=/path/to/fnpack-linux-amd64 ./build.sh
```

注意：`build.sh` 会 `cd` 进 `qbittorrent-ee/` 再调用 fnpack，
`FNPACK_BIN` 必须是绝对路径，不能用 `./tools/...` 相对路径。

产物：

```text
qbittorrent-ee_5.3.1-13_x86.fpk
```

## 在 NAS 上安装/升级（重要）

`appcenter-cli install-fpk` 对已安装应用会直接跳过，**即使版本更高也不会升级**。
需要先卸载（保留数据），再安装：

```bash
# 含安装向导的应用必须提供 env 文件
cat > /tmp/qbt-install.env <<'EOF'
wizard_username=admin
wizard_password=改成你的密码
wizard_password_confirm=改成你的密码
wizard_webui_port=8086
EOF
chmod 600 /tmp/qbt-install.env

sudo appcenter-cli uninstall qbittorrent-ee
sudo appcenter-cli install-fpk /path/to/qbittorrent-ee_5.3.1-13_x86.fpk --env /tmp/qbt-install.env
sudo appcenter-cli start qbittorrent-ee
```

卸载会保留 `/vol1/@appdata/qbittorrent-ee`、`/vol1/@appconf/qbittorrent-ee`
和下载目录，但操作前仍建议备份配置。

## 数据位置

| 内容 | 路径 |
| --- | --- |
| qBittorrent 配置、种子、fastresume | `/var/apps/qbittorrent-ee/var/qBittorrent/` |
| 下载目录 | 共享目录 `qbittorrent-ee/downloads` |
| 日志 | `/var/apps/qbittorrent-ee/var/logs/qbittorrent.log` |
| 端口记录 | `/var/apps/qbittorrent-ee/etc/webui_port` |

`/var/apps/qbittorrent-ee` 下的 `target/var/etc/home/tmp/meta` 都是符号链接，
指向 `/vol1/@appcenter`、`/vol1/@appdata`、`/vol1/@appconf` 等真实目录。
排查时建议直接看 `/vol1/@appdata/qbittorrent-ee`。

## 诊断命令

```bash
ps -eo user,pid,args | grep '[q]bittorrent-nox'

sudo tail -n 80 /vol1/@appdata/qbittorrent-ee/logs/qbittorrent.log

sudo stat -c '%U:%G %a %n' \
  /vol1/@appdata/qbittorrent-ee/qBittorrent/config/qBittorrent.conf

sudo ss -ltnp | grep -E '8086|63219'
```

正常情况下启动日志应包含 `Config: ... username=... password_hash=present`，
且不包含 `temporary password`。

## 回滚/备份

本次修复前在 NAS 上保留了完整数据目录备份：

```text
/vol1/@appdata/qbittorrent-ee.bak-20261205
```

其中包含安装时的原始 `qBittorrent.conf`。确认新版本稳定后可删除。

## 注意

- 不要把 NAS 密码或 WebUI 密码写进仓库或聊天记录；SSH 使用 key。
- 当前 fpk 未签名，只能手动安装。
- BT 端口固定 63219，公网使用需要路由器放行 TCP/UDP。
- WebUI 端口只在安装向导里设置；不要在 qBittorrent 自己的设置里改端口，
  否则飞牛桌面入口使用的端口不会跟着变。
- 修改 `cmd/main` 时不要给 `--profile` 再拼一层 `qBittorrent`。

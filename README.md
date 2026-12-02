# LKOps Host Runtime (`lkctl` / `taskflux-edge`)

本仓库存放 **LKOps（灵控）** 边缘宿主机运行时的白盒安装脚本、完整性校验清单（`SHA256SUMS`）与公开版本记录。安装全流程透明可审计，无需 `root` 权限，不修改系统路由表。

## 环境要求

- **系统与架构**：Linux（`x86_64` / `aarch64`），推荐 Ubuntu 20.04+ / Debian 11+
- **基础工具**：`curl`、`sha256sum`、`tmux`（>= 3.2）

## 1. 一键安装单文件运行时

脚本默认安装至当前用户的 `~/.local/bin` 目录，强制校验官方 `SHA-256` 摘要，并自动创建 `lkctl`（主控制命令简写）、`taskflux-device`（受控硬件桥）与 `taskflux-memory`（项目共享记忆）入口：

```bash
curl -fsSL https://dl.lkctl.com/install.sh | sh
```

指定版本号安装：

```bash
curl -fsSL https://dl.lkctl.com/install.sh | LKCTL_VERSION=0.5.144 sh
```

## 2. 三种接入模式

### 模式 A：3 分钟免配置配对绑机（推荐个人宿主机）
直接运行 `lkctl`（或 `taskflux-edge`），终端将打印 6 位数字配对码与二维码，打开手机端灵控 App 输入该 6 位码即可自动完成绑定与点对点加密直连：

```bash
# 默认配对，或携带 --org 锁定目标组织编码：
lkctl pair --org <组织编码>
```

### 模式 B：6 位协助码临时远程诊断（现场 FAE / 外部协作，用完即焚）
受邀协助方无需注册账号、无需写入持久化配置，凭主控方签发的 6 位临时协助码单行连入（进程退出或倒计时结束后自动销毁虚拟节点）：

```bash
lkctl join --guest <6位协助码>
```

### 模式 C：令牌文件无人值守注册（服务器常驻自启）
适用于云服务器或实验室固定工控机，使用 `0600` 权限文件兑换身份并安装带 `KillMode=process` 保护的用户级 `systemd` 服务：

```bash
install -d -m 0700 ~/.config/lingkong
umask 077 && printf '%s\n' '<一次性接入码>' > ~/.config/lingkong/enroll.token

lkctl join \
  --url https://api.lkctl.com \
  --token-file ~/.config/lingkong/enroll.token \
  --install-service

rm -f ~/.config/lingkong/enroll.token
systemctl --user enable --now taskflux-edge
lkctl doctor --config --unit
```

## 3. 独立校验安装包完整性

```bash
curl -fsSLO https://dl.lkctl.com/releases/latest/SHA256SUMS
sha256sum -c SHA256SUMS --ignore-missing
```

#!/bin/sh
# LKOps (灵控 · lkctl.com) Linux Edge Runtime White-Box Installer
# 特性：强制 HTTPS TLSv1.2+ | 单一 release.json 指针解析 | 强制 SHA-256 校验 | 非特权原子安装
set -eu

LKCTL_DL_BASE="${LKCTL_DL_BASE:-${LKOPS_DL_BASE:-https://dl.lkctl.com}}"
LKCTL_VERSION="${LKCTL_VERSION:-${LKOPS_VERSION:-latest}}"
LKCTL_BIN_DIR="${LKCTL_BIN_DIR:-${LKOPS_BIN_DIR:-$HOME/.local/bin}}"
LKCTL_ORG="${LKCTL_ORG:-${TASKFLUX_ORG:-}}"
RUN_PAIR=0

log() { printf '[lkctl] %s\n' "$*"; }
err() { printf '[lkctl] ERROR: %s\n' "$*" >&2; exit 1; }

while [ "$#" -gt 0 ]; do
    case "$1" in
        --bin-dir)
            [ "$#" -ge 2 ] || err "--bin-dir 缺少目录参数"
            LKCTL_BIN_DIR="$2"; shift 2 ;;
        --bin-dir=*)
            LKCTL_BIN_DIR="${1#*=}"; shift ;;
        --version)
            [ "$#" -ge 2 ] || err "--version 缺少版本参数"
            LKCTL_VERSION="$2"; shift 2 ;;
        --version=*)
            LKCTL_VERSION="${1#*=}"; shift ;;
        --org)
            [ "$#" -ge 2 ] || err "--org 缺少组织编码参数"
            LKCTL_ORG="$2"; shift 2 ;;
        --org=*)
            LKCTL_ORG="$1"; LKCTL_ORG="${LKCTL_ORG#*=}"; shift ;;
        --pair)
            RUN_PAIR=1; shift ;;
        -h|--help)
            printf 'Usage: install.sh [--bin-dir <DIR>] [--version <VER>] [--org <ORG>] [--pair]\n'
            exit 0 ;;
        *)
            err "未知参数: $1" ;;
    esac
done

if [ -n "$LKCTL_ORG" ]; then
    printf '%s' "$LKCTL_ORG" | grep -Eq '^[A-Za-z0-9_-]{1,64}$' || err "非法组织编码 --org: $LKCTL_ORG"
fi

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || err "缺少必要命令: $1"
}

need_cmd curl
need_cmd sha256sum
need_cmd uname
need_cmd mktemp
need_cmd awk

OS="$(uname -s)"
[ "$OS" = "Linux" ] || err "当前安装脚本仅支持 Linux (检测到: $OS)"

ARCH_RAW="$(uname -m)"
case "$ARCH_RAW" in
    x86_64|amd64)   PLATFORM="linux-x86_64" ;;
    aarch64|arm64)  PLATFORM="linux-aarch64" ;;
    *)              err "暂不支持的 CPU 架构: $ARCH_RAW" ;;
esac

TMP_DIR="$(mktemp -d)"
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT INT TERM

ARTIFACT="taskflux-edge-${PLATFORM}"

if [ "$LKCTL_VERSION" = "latest" ]; then
    POINTER_URL="${LKCTL_DL_BASE%/}/releases/latest/release.json"
    curl -fsSL --proto '=https' --tlsv1.2 --retry 3 -o "${TMP_DIR}/release.json" "$POINTER_URL"
    RESOLVED_VER="$(tr -d '\r\n ' < "${TMP_DIR}/release.json" | sed -n 's/.*"edge_version":"\([0-9][0-9A-Za-z._-]*\)".*/\1/p')"
    printf '%s' "$RESOLVED_VER" | grep -Eq '^[0-9]+(\.[0-9]+){2,3}(-[A-Za-z0-9._-]+)?$' || err "无法从 ${POINTER_URL} 解析合法 edge_version"
    RELEASE_PATH="releases/v${RESOLVED_VER}"
else
    printf '%s' "$LKCTL_VERSION" | grep -Eq '^v?[0-9]+(\.[0-9]+){2,3}(-[A-Za-z0-9._-]+)?$' || err "非法版本号: $LKCTL_VERSION"
    RELEASE_PATH="releases/v${LKCTL_VERSION#v}"
fi

BIN_URL="${LKCTL_DL_BASE%/}/${RELEASE_PATH}/${ARTIFACT}"
SUM_URL="${LKCTL_DL_BASE%/}/${RELEASE_PATH}/SHA256SUMS"

log "平台: ${PLATFORM} | 下载源: ${LKCTL_DL_BASE}/${RELEASE_PATH}"
curl -fL --proto '=https' --tlsv1.2 --retry 3 -o "${TMP_DIR}/${ARTIFACT}" "$BIN_URL"
curl -fsSL --proto '=https' --tlsv1.2 --retry 3 -o "${TMP_DIR}/SHA256SUMS" "$SUM_URL"

EXPECTED_SHA="$(awk -v target="$ARTIFACT" '$2 == target || $2 == ("*" target) { print $1; exit }' "${TMP_DIR}/SHA256SUMS")"
[ -n "$EXPECTED_SHA" ] || err "SHA256SUMS 中未找到 ${ARTIFACT} 条目，已中止安装"

ACTUAL_SHA="$(sha256sum "${TMP_DIR}/${ARTIFACT}" | awk '{ print $1 }')"
if [ "$EXPECTED_SHA" != "$ACTUAL_SHA" ]; then
    err "SHA-256 摘要不匹配! 期望: ${EXPECTED_SHA}, 实际: ${ACTUAL_SHA}"
fi
log "SHA-256 校验通过: ${ACTUAL_SHA}"

umask 077
mkdir -p "$HOME/.config/lingkong"
umask 022
mkdir -p "$LKCTL_BIN_DIR"

TARGET_BIN="${LKCTL_BIN_DIR}/taskflux-edge"
TMP_INSTALL="${LKCTL_BIN_DIR}/.taskflux-edge.tmp.$$"
cp "${TMP_DIR}/${ARTIFACT}" "$TMP_INSTALL"
chmod 0755 "$TMP_INSTALL"
mv -f "$TMP_INSTALL" "$TARGET_BIN"

ln -sf taskflux-edge "${LKCTL_BIN_DIR}/lkctl"
ln -sf taskflux-edge "${LKCTL_BIN_DIR}/taskflux-device"
ln -sf taskflux-edge "${LKCTL_BIN_DIR}/taskflux-memory"

log "安装完成: ${TARGET_BIN} (已链接 lkctl / taskflux-device / taskflux-memory)"
case ":${PATH:-}:" in
    *":${LKCTL_BIN_DIR}:"*) ;;
    *) log "提示: 请将 ${LKCTL_BIN_DIR} 加入 PATH -> export PATH=\"${LKCTL_BIN_DIR}:\$PATH\"" ;;
esac

if [ "$RUN_PAIR" -eq 1 ]; then
    if [ -n "$LKCTL_ORG" ]; then
        exec "$TARGET_BIN" pair "--org=${LKCTL_ORG}"
    else
        exec "$TARGET_BIN" pair
    fi
elif [ -n "$LKCTL_ORG" ]; then
    case "$LKCTL_ORG" in
        -*) log "下一步配对命令: ${LKCTL_BIN_DIR}/lkctl pair --org=${LKCTL_ORG}" ;;
        *)  log "下一步配对命令: ${LKCTL_BIN_DIR}/lkctl pair --org ${LKCTL_ORG}" ;;
    esac
fi

#!/usr/bin/env bash
set -euo pipefail

APP_DIR="${WB2API_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}"
SERVICE="wb2api.service"
ARCHIVE=""
FORCE=false
NO_SERVICE=false

usage() {
  cat <<EOF
用法: $0 [-i] 备份包.tar.gz [选项]

  -i FILE       指定备份包（也可直接作为第一个位置参数）
  --force       目标已有 config.json / auths/*.json / state.json 时强制覆盖
  --no-service  只恢复文件，不调用 systemd 安装脚本、不启动服务
  -h|--help     显示帮助

默认会恢复文件、收紧权限，并调用 install-wb2api-service.sh 启用+启动服务。
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -i)
      ARCHIVE="${2:-}"
      [[ -n "$ARCHIVE" ]] || { echo "-i 需要文件名" >&2; exit 1; }
      shift 2
      ;;
    --force)
      FORCE=true
      shift
      ;;
    --no-service)
      NO_SERVICE=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "未知参数: $1（查看帮助请加 --help）" >&2
      exit 1
      ;;
    *)
      if [[ -z "$ARCHIVE" ]]; then
        ARCHIVE="$1"
        shift
      else
        echo "只能指定一个备份包" >&2
        exit 1
      fi
      ;;
  esac
done

[[ -n "$ARCHIVE" ]] || { echo "请指定备份包" >&2; usage >&2; exit 1; }
[[ -f "$ARCHIVE" ]] || { echo "备份包不存在: $ARCHIVE" >&2; exit 1; }

if [[ ${EUID} -ne 0 ]]; then
  if command -v sudo >/dev/null 2>&1; then
    exec sudo -E "$0" "$@"
  fi
  echo "请以 root 运行本脚本（sudo bash $0）" >&2
  exit 1
fi

tar -tzf "$ARCHIVE" >/dev/null 2>&1 || { echo "不是有效的 tar.gz: $ARCHIVE" >&2; exit 1; }
tar -tzf "$ARCHIVE" | grep -q '^auths/' || { echo "备份包里缺少 auths/" >&2; exit 1; }
tar -tzf "$ARCHIVE" | grep -q '^config.json$' || { echo "备份包里缺少 config.json" >&2; exit 1; }
tar -tzf "$ARCHIVE" | grep -q '^data/' || { echo "备份包里缺少 data/state.json" >&2; exit 1; }

if [[ "$FORCE" == false ]]; then
  conflicts=()
  [[ -f "$APP_DIR/config.json" ]] && conflicts+=("config.json")
  if compgen -G "$APP_DIR/auths/workbuddy-*.json" >/dev/null; then
    conflicts+=("auths/workbuddy-*.json")
  fi
  [[ -f "$APP_DIR/data/state.json" ]] && conflicts+=("data/state.json")
  if ((${#conflicts[@]} > 0)); then
    echo "目标位置已有文件，避免覆盖: ${conflicts[*]}" >&2
    echo "确认覆盖请加 --force" >&2
    exit 1
  fi
fi

KEEP_RESTART=false
if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet "$SERVICE" 2>/dev/null; then
  systemctl stop "$SERVICE"
  KEEP_RESTART=true
fi

trap 'if [[ "$KEEP_RESTART" == true ]]; then systemctl start "$SERVICE" >/dev/null 2>&1 || true; fi' EXIT

tar -xzf "$ARCHIVE" -C "$APP_DIR" --no-same-owner

install -d -m 700 "$APP_DIR/auths" "$APP_DIR/data"
chmod 600 "$APP_DIR/config.json"
find "$APP_DIR/auths" -maxdepth 1 -type f -name '*.json' -exec chmod 600 {} +
if [[ -f "$APP_DIR/data/state.json" ]]; then
  chmod 600 "$APP_DIR/data/state.json"
fi

if [[ "$NO_SERVICE" == false ]]; then
  bash "$APP_DIR/scripts/install-wb2api-service.sh"
  KEEP_RESTART=false
  trap - EXIT
elif [[ "$KEEP_RESTART" == true ]]; then
  systemctl start "$SERVICE"
  KEEP_RESTART=false
  trap - EXIT
  echo "文件已恢复（未改 systemd），原服务已重新启动"
else
  echo "文件已恢复（未改 systemd）。如需启动: systemctl start $SERVICE"
fi

echo "恢复完成"

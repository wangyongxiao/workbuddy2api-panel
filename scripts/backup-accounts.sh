#!/usr/bin/env bash
set -euo pipefail

APP_DIR="${WB2API_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}"
SERVICE="wb2api.service"
FULL=false
NO_STOP=false
OUT=""

usage() {
  cat <<EOF
用法: $0 [选项] [-o 输出文件]

  -o FILE    指定压缩包路径（默认: $APP_DIR/backups/wb2api-accounts-<时间>.tar.gz）
  --full     连整个 data/ 一起打包（用量/积分历史/请求日志；默认只打包 state.json）
  --no-stop  不临时停止服务（默认短暂停服再自动恢复，保证快照一致）
  -h|--help  显示帮助
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -o)
      OUT="${2:-}"
      [[ -n "$OUT" ]] || { echo "-o 需要文件名" >&2; exit 1; }
      shift 2
      ;;
    --full)
      FULL=true
      shift
      ;;
    --no-stop)
      NO_STOP=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "未知参数: $1（查看帮助请加 --help）" >&2
      exit 1
      ;;
  esac
done

if [[ ${EUID} -ne 0 ]]; then
  if command -v sudo >/dev/null 2>&1; then
    exec sudo -E "$0" "$@"
  fi
  echo "请以 root 运行本脚本（sudo bash $0）" >&2
  exit 1
fi

[[ -d "$APP_DIR/auths" ]] || { echo "缺少目录: $APP_DIR/auths" >&2; exit 1; }
[[ -f "$APP_DIR/config.json" ]] || { echo "缺少配置: $APP_DIR/config.json" >&2; exit 1; }

if [[ "$FULL" == true ]]; then
  [[ -d "$APP_DIR/data" ]] || { echo "缺少目录: $APP_DIR/data" >&2; exit 1; }
  DATA_ITEM="data"
else
  [[ -f "$APP_DIR/data/state.json" ]] || { echo "缺少状态文件: $APP_DIR/data/state.json" >&2; exit 1; }
  DATA_ITEM="data/state.json"
fi

if [[ -z "$OUT" ]]; then
  install -d -m 700 "$APP_DIR/backups"
  OUT="$APP_DIR/backups/wb2api-accounts-$(date +%Y%m%d-%H%M%S).tar.gz"
else
  OUT_DIR="$(dirname -- "$OUT")"
  if [[ -z "$OUT_DIR" || "$OUT_DIR" == "/" ]]; then
    echo "输出目录不能是根目录，请用 -o 指定具体路径（例如 backups/xxx.tar.gz）" >&2
    exit 1
  fi
  if [[ ! -d "$OUT_DIR" ]]; then
    install -d -m 700 "$OUT_DIR"
  fi
  RESOLVED_DIR="$(cd -- "$OUT_DIR" && pwd)" || {
    echo "无法进入输出目录: $OUT_DIR" >&2
    exit 1
  }
  OUT="$RESOLVED_DIR/$(basename -- "$OUT")"
fi

WAS_ACTIVE=false
if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet "$SERVICE" 2>/dev/null; then
  WAS_ACTIVE=true
fi

restart_service() {
  if [[ "$WAS_ACTIVE" == true ]]; then
    systemctl start "$SERVICE" >/dev/null 2>&1 || true
  fi
}

if [[ "$NO_STOP" == false && "$WAS_ACTIVE" == true ]]; then
  systemctl stop "$SERVICE"
  trap restart_service EXIT
fi

umask 077
tar -czf "$OUT" -C "$APP_DIR" auths "$DATA_ITEM" config.json
chmod 600 "$OUT"

if [[ "$WAS_ACTIVE" == true && "$NO_STOP" == false ]]; then
  trap - EXIT
  systemctl start "$SERVICE"
fi

echo "备份完成: $OUT"
echo "大小: $(du -h "$OUT" | cut -f1)"
echo "恢复: bash $APP_DIR/scripts/restore-accounts.sh $OUT"

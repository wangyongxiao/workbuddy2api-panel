#!/usr/bin/env bash
set -euo pipefail

APP_DIR="${WB2API_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}"
EXAMPLE="${APP_DIR}/config.example.json"
CFG="${APP_DIR}/config.json"
BIN="${APP_DIR}/wb2api"
UNIT_SRC="${APP_DIR}/deploy/wb2api.service"
UNIT_DST="/etc/systemd/system/wb2api.service"
SERVICE="wb2api.service"

if [[ ${EUID} -ne 0 ]]; then
  if command -v sudo >/dev/null 2>&1; then
    exec sudo -E "$0" "$@"
  fi
  echo "请以 root 运行本脚本（sudo bash $0）" >&2
  exit 1
fi

command -v systemctl >/dev/null 2>&1 || { echo "未找到 systemctl" >&2; exit 1; }
[[ -f "$UNIT_SRC" ]] || { echo "缺少 systemd 单元模板: $UNIT_SRC" >&2; exit 1; }

if [[ ! -f "$CFG" ]]; then
  [[ -f "$EXAMPLE" ]] || { echo "缺少配置模板: $EXAMPLE" >&2; exit 1; }
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$EXAMPLE" "$CFG" <<'PY'
import json, os, secrets, sys
src, dst = sys.argv[1], sys.argv[2]
with open(src, encoding="utf-8") as f:
    cfg = json.load(f)
if not cfg.get("api_key"):
    cfg["api_key"] = "sk-" + secrets.token_urlsafe(24)
with open(dst, "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
    f.write("\n")
os.chmod(dst, 0o600)
PY
  else
    cp "$EXAMPLE" "$CFG"
    chmod 600 "$CFG"
  fi
  echo "已生成配置: $CFG（api_key 已随机生成）"
fi

if [[ ! -x "$BIN" ]]; then
  command -v go >/dev/null 2>&1 || { echo "未找到 wb2api 二进制且系统无 Go，无法构建" >&2; exit 1; }
  (
    cd "$APP_DIR"
    CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o "$BIN" ./cmd/server
  )
  echo "已构建二进制: $BIN"
fi

install -d -m 755 "$APP_DIR/auths" "$APP_DIR/data"

if [[ "$APP_DIR" == "/home/w/workbuddy2api-panel" ]]; then
  install -m 644 "$UNIT_SRC" "$UNIT_DST"
else
  sed "s#/home/w/workbuddy2api-panel#${APP_DIR}#g" "$UNIT_SRC" > "$UNIT_DST"
  chmod 644 "$UNIT_DST"
fi

systemctl daemon-reload
systemctl enable "$SERVICE"
systemctl restart "$SERVICE"

echo
echo "wb2api 已加入 systemd 并启动"
echo "状态: systemctl status $SERVICE --no-pager"
echo "日志: journalctl -u $SERVICE -f"
echo "面板: http://127.0.0.1:7863/panel/"

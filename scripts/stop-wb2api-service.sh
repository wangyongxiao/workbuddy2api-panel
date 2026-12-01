#!/usr/bin/env bash
set -euo pipefail

SERVICE="wb2api.service"
DISABLE=true

for arg in "$@"; do
  case "$arg" in
    --disable)
      DISABLE=true
      ;;
    --keep-enabled|--no-disable)
      DISABLE=false
      ;;
    -h|--help)
      echo "用法: $0 [--keep-enabled]"
      echo "  默认停止服务并关闭开机自启"
      echo "  --keep-enabled  只停止服务，保留开机自启"
      exit 0
      ;;
    *)
      echo "未知参数: $arg（查看用法请加 --help）" >&2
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

command -v systemctl >/dev/null 2>&1 || { echo "未找到 systemctl" >&2; exit 1; }

systemctl stop "$SERVICE"

if [[ "$DISABLE" == true ]]; then
  systemctl disable "$SERVICE"
  echo "wb2api 已停止，并已关闭开机自启"
else
  echo "wb2api 已停止（保留开机自启）"
fi

if systemctl is-active --quiet "$SERVICE"; then
  echo "警告: 服务似乎仍在运行" >&2
  exit 1
fi

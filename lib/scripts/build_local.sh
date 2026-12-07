#!/usr/bin/env bash
# 兼容旧入口；与正式构建共用版本号，避免同一天重复编号。
set -euo pipefail
exec bash "$(dirname "$0")/build_pilione.sh" "$@"

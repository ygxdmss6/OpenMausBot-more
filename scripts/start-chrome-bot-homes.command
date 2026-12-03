#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
echo "================================================================"
echo "  OpenMausBot 浏览器防抢鼠标 · 专属 Chrome 资料驻留向导"
echo "================================================================"
echo "  - 仅监听本机 127.0.0.1 CDP，绝不占用物理鼠标或系统键盘焦点"
echo "  - 每个资料槽拥有独立可见 Chrome 窗口，登录态持久保存，随时可人工接管"
echo ""

/usr/bin/python3 "$SCRIPT_DIR/setup_chrome_bot_homes.py" "$@"

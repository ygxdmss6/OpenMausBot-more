#!/usr/bin/env bash
set -euo pipefail

# OpenMausBot iOS 本机快速编译与 Wi-Fi 无线覆盖安装脚本
# 支持：
#   ./sync-device.sh                  增量编译并无线安装/拉起已配对 iPhone
#   ./sync-device.sh --device <ID>    指定目标 iPhone（UDID 或设备名称关键词）
#   ./sync-device.sh --sim            编译并在 iOS 模拟器中启动
#   ./sync-device.sh --setup-xcode    检查磁盘空间并输出外置盘安装 Xcode 指引

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DERIVED_DATA="${DERIVED_DATA_DIR:-$IOS_DIR/DerivedData}"
MODE="device"
DEVICE_QUERY=""
CONFIGURATION="Debug"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --sim|--simulator)
      MODE="simulator"
      shift
      ;;
    --setup-xcode)
      MODE="setup"
      shift
      ;;
    --device)
      DEVICE_QUERY="${2:-}"
      shift 2
      ;;
    --release)
      CONFIGURATION="Release"
      shift
      ;;
    -h|--help)
      sed -n '3,12p' "$0"
      exit 0
      ;;
    *)
      echo "未知参数：$1" >&2
      exit 1
      ;;
  esac
done

find_xcode_app() {
  if [[ -n "${XCODE_APP:-}" && -d "${XCODE_APP}/Contents/Developer" ]]; then
    echo "$XCODE_APP"
    return 0
  fi
  if [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    echo "/Applications/Xcode.app"
    return 0
  fi
  # 自动探测任意已挂载外置卷下的 Xcode*.app（免占用 Mac 内置系统盘空间）
  local vol candidate
  for vol in /Volumes/*; do
    [[ -d "$vol" ]] || continue
    for candidate in "$vol"/Xcode*.app "$vol"/Apps/Xcode*.app "$vol"/Developer/Xcode*.app; do
      if [[ -d "$candidate/Contents/Developer" ]]; then
        echo "$candidate"
        return 0
      fi
    done
  done
  return 1
}

if [[ "$MODE" == "setup" ]]; then
  echo "=== Mac 磁盘空间诊断 ==="
  df -h / /Volumes/* 2>/dev/null | awk 'NR==1 || /\/$/ || /\/Volumes\//'
  echo ""
  if FOUND="$(find_xcode_app)"; then
    echo "✅ 已检测到可用 Xcode：$FOUND"
    echo "可执行以下命令切换默认开发者目录："
    echo "  sudo xcode-select -s \"$FOUND/Contents/Developer\""
    echo "  xcodebuild -runFirstLaunch"
  else
    echo "⚠️ 当前未检测到完整版 Xcode.app。"
    echo "建议直接将 Xcode 安装到容量充足的外置硬盘（不占系统盘）："
    echo "  1. 从 Apple Developer 官网下载 Xcode.xip，解压后直接拖到外置盘根目录（如 /Volumes/外置盘/Xcode.app）"
    echo "  2. 指向该外置盘 Xcode："
    echo "     sudo xcode-select -s \"/Volumes/外置盘/Xcode.app/Contents/Developer\""
    echo "     sudo xcodebuild -license accept"
    echo "     xcodebuild -runFirstLaunch"
    echo "  3. 安装 XcodeGen：brew install xcodegen"
    echo "  4. 复制 ios/Config/Local.xcconfig.example 为 ios/Config/Local.xcconfig 并填写个人 Apple Team ID"
    echo "  5. 之后每次只需运行本脚本，即可 20~40 秒 Wi-Fi 无线覆盖安装到 iPhone！"
  fi
  exit 0
fi

XCODE_FOUND="$(find_xcode_app || true)"
if [[ -z "$XCODE_FOUND" ]]; then
  echo "❌ 未检测到完整版 Xcode.app（当前仅安装 CommandLineTools 时无法直接对真机签名编译）。" >&2
  echo "💡 可选两条路：" >&2
  echo "   1) 运行 '$0 --setup-xcode' 查看外置硬盘零负担安装 Xcode 指引（装好后 20~40 秒无线直推）；" >&2
  echo "   2) 直接使用 GitHub Actions 自动产出的 .ipa，通过手机 SideStore 远程更新（无需本机装 Xcode）。" >&2
  exit 1
fi

export DEVELOPER_DIR="$XCODE_FOUND/Contents/Developer"
echo "📦 使用 Xcode：$XCODE_FOUND"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "❌ 未安装 xcodegen，请先执行：brew install xcodegen" >&2
  exit 1
fi

cd "$IOS_DIR"
echo "🔧 正在同步生成 OpenMausBot.xcodeproj..."
xcodegen generate --use-cache

mkdir -p "$DERIVED_DATA"

if [[ "$MODE" == "simulator" ]]; then
  SIM_UDID="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
data = json.load(sys.stdin)["devices"]
booted, fallback = None, None
for runtime, devs in sorted(data.items(), reverse=True):
    if "iOS" not in runtime:
        continue
    for d in devs:
        if not d.get("isAvailable"):
            continue
        if "iPhone" in d.get("name", ""):
            if d.get("state") == "Booted":
                booted = d["udid"]
                break
            if fallback is None:
                fallback = d["udid"]
    if booted:
        break
print(booted or fallback or "")
')"
  if [[ -z "$SIM_UDID" ]]; then
    echo "❌ 未找到可用的 iPhone 模拟器，请先在 Xcode -> Settings -> Components 下载 iOS Simulator 运行时。" >&2
    exit 1
  fi
  echo "📱 编译并启动 iOS 模拟器（UDID: $SIM_UDID）..."
  xcodebuild \
    -project OpenMausBot.xcodeproj \
    -scheme OpenMausBot \
    -configuration "$CONFIGURATION" \
    -destination "id=$SIM_UDID" \
    -derivedDataPath "$DERIVED_DATA" \
    build
  APP_BUNDLE="$DERIVED_DATA/Build/Products/${CONFIGURATION}-iphonesimulator/OpenMausBot.app"
  BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_BUNDLE/Info.plist")"
  open -a Simulator
  xcrun simctl boot "$SIM_UDID" 2>/dev/null || true
  xcrun simctl install "$SIM_UDID" "$APP_BUNDLE"
  xcrun simctl launch "$SIM_UDID" "$BUNDLE_ID"
  echo "✅ 已在 iOS 模拟器安装并启动 OpenMausBot！"
  exit 0
fi

# 真机 Wi-Fi / USB 无线覆盖安装模式
LOCAL_XCCONFIG="$IOS_DIR/Config/Local.xcconfig"
if [[ ! -f "$LOCAL_XCCONFIG" ]] || grep -q "YOUR_TEAM_ID_HERE" "$LOCAL_XCCONFIG"; then
  echo "❌ 尚未配置个人签名文件：$LOCAL_XCCONFIG" >&2
  echo "请执行：" >&2
  echo "  cp \"$IOS_DIR/Config/Local.xcconfig.example\" \"$LOCAL_XCCONFIG\"" >&2
  echo "然后填入你的 Apple DEVELOPMENT_TEAM（10 位 Team ID）和自定义 PRODUCT_BUNDLE_IDENTIFIER。" >&2
  exit 1
fi

DEV_JSON="$(mktemp "${TMPDIR:-/tmp}/openmausbot-devices.XXXXXX.json")"
trap 'rm -f "$DEV_JSON"' EXIT
xcrun devicectl list devices --json-output "$DEV_JSON" >/dev/null

DEVICE_LINE="$(python3 - "$DEV_JSON" "$DEVICE_QUERY" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
query = sys.argv[2].strip().lower()
devices = data.get("result", {}).get("devices", [])
candidates = []
for d in devices:
    hw = d.get("hardwareProperties", {})
    if hw.get("platform") != "iOS":
        continue
    props = d.get("deviceProperties", {})
    conn = d.get("connectionProperties", {})
    name = props.get("name", "iPhone")
    udid = hw.get("udid") or d.get("identifier")
    dev_id = d.get("identifier")
    tunnel = conn.get("tunnelState", "")
    pairing = conn.get("pairingState", "")
    if pairing != "paired":
        continue
    if query and query not in name.lower() and query not in str(udid).lower() and query not in str(dev_id).lower():
        continue
    score = 0 if tunnel == "connected" else 1
    candidates.append((score, name, dev_id, udid))
candidates.sort(key=lambda x: x[0])
if candidates:
    _, name, dev_id, udid = candidates[0]
    print(f"{name}\t{dev_id}\t{udid}")
PY
)"

if [[ -z "$DEVICE_LINE" ]]; then
  echo "❌ 未检测到已配对的 iPhone。" >&2
  echo "首次配对步骤：" >&2
  echo "  1. 用数据线将 iPhone 连接至本机，在手机上点「信任此电脑」并开启「设置 -> 隐私与安全性 -> 开发者模式」；" >&2
  echo "  2. 在 Xcode -> Window -> Devices and Simulators 勾选「Connect via network」；" >&2
  echo "  3. 配对完成后即可拔掉数据线，以后随时通过 Wi-Fi 一键覆盖同步！" >&2
  exit 1
fi

IFS=$'\t' read -r DEVICE_NAME DEVICE_CTRL_ID DEVICE_UDID <<<"$DEVICE_LINE"
echo "📲 目标真机：$DEVICE_NAME (UDID: $DEVICE_UDID)"
echo "⚡️ 正在增量编译（缓存位于 $DERIVED_DATA）..."

xcodebuild \
  -project OpenMausBot.xcodeproj \
  -scheme OpenMausBot \
  -configuration "$CONFIGURATION" \
  -destination "id=$DEVICE_UDID" \
  -derivedDataPath "$DERIVED_DATA" \
  -allowProvisioningUpdates \
  build

APP_BUNDLE="$DERIVED_DATA/Build/Products/${CONFIGURATION}-iphoneos/OpenMausBot.app"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_BUNDLE/Info.plist")"

echo "🚀 正在无线覆盖安装至 $DEVICE_NAME（自动保留登录态与聊天缓存）..."
xcrun devicectl device install app --device "$DEVICE_CTRL_ID" "$APP_BUNDLE"

echo "✨ 正在自动拉起 OpenMausBot..."
xcrun devicectl device process launch --device "$DEVICE_CTRL_ID" --terminate-existing "$BUNDLE_ID" >/dev/null 2>&1 || true

echo "✅ 同步完成！$DEVICE_NAME 已更新至最新版 OpenMausBot。"

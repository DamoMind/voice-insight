#!/bin/bash
set -e

echo "🎙️ VoiceInsight 一键安装脚本"
echo "================================"

# 1. 检查依赖
if ! command -v xcodegen &>/dev/null; then
  echo "📦 安装 xcodegen..."
  if command -v brew &>/dev/null; then
    brew install xcodegen
  else
    echo "❌ 需要先安装 Homebrew: https://brew.sh"
    exit 1
  fi
fi

# 2. 生成 Xcode 项目
echo "🔨 生成 Xcode 项目..."
xcodegen generate

# 3. 检测连接的 iPhone
echo "📱 检测 iPhone..."
DEVICE_ID=$(xcrun xctrace list devices 2>/dev/null | grep -E "iPhone.*\(([0-9a-f-]{36})\)" | grep -v Simulator | head -1 | grep -oE '[0-9a-f-]{36}')

if [ -z "$DEVICE_ID" ]; then
  echo ""
  echo "⚠️  没有检测到已连接的 iPhone"
  echo "请用 USB 连接 iPhone，然后在 iPhone 上信任这台电脑，再重新运行此脚本"
  echo ""
  echo "或者直接用 Xcode 打开项目手动安装："
  echo "  open VoiceInsight.xcodeproj"
  exit 1
fi

DEVICE_NAME=$(xcrun xctrace list devices 2>/dev/null | grep "$DEVICE_ID" | sed 's/ ([0-9].*//')
echo "✅ 找到设备: $DEVICE_NAME ($DEVICE_ID)"

# 4. Team ID 参数
TEAM_ID=${1:-""}
if [ -z "$TEAM_ID" ]; then
  echo ""
  echo "⚠️  需要你的 Apple Developer Team ID"
  echo "在 Xcode → Settings → Accounts 里可以找到（10位字母数字）"
  echo ""
  echo "用法: ./install.sh YOUR_TEAM_ID"
  echo "例如: ./install.sh ABC1234DEF"
  echo ""
  echo "或者直接用 Xcode 打开: open VoiceInsight.xcodeproj"
  exit 1
fi

# 5. 编译
echo "⚙️  编译中（这需要几分钟）..."
xcodebuild \
  -project VoiceInsight.xcodeproj \
  -scheme VoiceInsight \
  -destination "id=$DEVICE_ID" \
  -configuration Debug \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGN_STYLE=Automatic \
  clean build 2>&1 | grep -E "(error:|Build succeeded|Build FAILED|Installing)" || true

# 6. 安装到设备
echo "📲 安装到设备..."
APP_PATH=$(find ~/Library/Developer/Xcode/DerivedData -name "VoiceInsight.app" -path "*/Debug-iphoneos/*" 2>/dev/null | head -1)

if [ -z "$APP_PATH" ]; then
  echo "❌ 找不到编译产物，请检查编译错误"
  echo "直接用 Xcode 打开: open VoiceInsight.xcodeproj"
  exit 1
fi

xcrun devicectl device install app --device "$DEVICE_ID" "$APP_PATH" 2>/dev/null && echo "🎉 安装成功！" || echo "⚠️  请在 Xcode 中点 Run 完成安装"

echo ""
echo "首次打开需要：设置 → 通用 → VPN与设备管理 → 信任开发者"

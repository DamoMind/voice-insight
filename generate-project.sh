#!/bin/bash
set -e

echo "🔧 VoiceInsight - Xcode Project Generator"
echo "==========================================="

# Check for XcodeGen
if ! command -v xcodegen &> /dev/null; then
    echo "📦 Installing XcodeGen..."
    brew install xcodegen
fi

# Generate Xcode project
echo "🏗️  Generating Xcode project..."
cd "$(dirname "$0")"
xcodegen generate

echo ""
echo "✅ Done! Open VoiceInsight.xcodeproj in Xcode."
echo ""
echo "⚠️  Before building:"
echo "  1. Set your Development Team in Xcode (Signing & Capabilities)"
echo "  2. Change bundle ID if needed (com.voiceinsight.app)"
echo "  3. Select your iPhone/Watch as target device"
echo "  4. Build & Run (⌘R)"
echo ""
echo "📱 First run on device:"
echo "  - Grant microphone permission when prompted"
echo "  - Go to Settings tab to enter your OpenAI/Claude API key"
echo "  - Watch app will auto-install if Apple Watch is paired"

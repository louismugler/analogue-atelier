#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
task_cache="$(mktemp -d "${TMPDIR:-/tmp}/dunkelkammer-build.XXXXXX")"
trap 'rm -rf "$task_cache"' EXIT
plugin="build/Analogue Atelier.lrplugin"
app="$plugin/Analogue Atelier.app"
mkdir -p "$app/Contents/MacOS"
cp lightroom/*.lua "$plugin/"
cp resources/Info.plist "$app/Contents/Info.plist"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos13.0 \
  -module-cache-path "$task_cache" \
  source/Finish.swift source/FinishAmountTests.swift source/Subject.swift source/SubjectUI.swift source/WelcomeUI.swift source/SubjectTests.swift source/CreativeTools.swift source/CreativeUI.swift source/CreativeTests.swift source/LensMotion.swift source/LensMotionUI.swift source/LensMotionTests.swift source/Prism.swift source/PrismUI.swift source/PrismTests.swift source/Flares.swift source/FlareUI.swift source/FlareTests.swift source/Optics.swift source/OpticsUI.swift source/OpticsTests.swift source/Recovery.swift source/RecoveryTests.swift source/Workflow.swift source/WorkflowTests.swift source/Features.swift source/Engine.swift source/FeatureTests.swift source/FeatureUI.swift source/Editor.swift source/BatchFilmstripTests.swift source/FrameCanvasTests.swift source/main.swift -o "$app/Contents/MacOS/Dunkelkammer" \
  -framework AppKit -framework SwiftUI -framework CoreImage -framework ImageIO -framework UniformTypeIdentifiers -framework CoreText -framework Vision -framework CryptoKit
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built Analogue Atelier for Apple Silicon."

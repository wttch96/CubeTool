#!/bin/bash
# 直接使用 App 同一模型、解析器和资料，测试不依赖 Xcode 模拟器。
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp CubeTool/Resource/Training/GANTraining.json Tests/FormulaAudit.json "$tmp/"
swiftc CubeTool/Entity/CubeTransition.swift CubeTool/Training/TrainingCube.swift \
  CubeTool/Training/TrainingLibrary.swift CubeTool/Training/TrainingPlayback.swift CubeTool/Training/TrainingFacelets.swift CubeTool/Training/TrainingMemory.swift CubeTool/Training/TrainingScanState.swift Tests/TrainingRegression.swift -o "$tmp/validate"
"$tmp/validate" "$tmp"

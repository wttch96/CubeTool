#!/bin/bash
# 直接使用 App 同一模型、解析器和资料，测试不依赖 Xcode 模拟器。
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
find CubeTool/Resource -name F2L-transition.json -exec cp {} "$tmp/" \;
find CubeTool/Resource -name StateList.json -exec cp {} "$tmp/" \;
cp CubeTool/Resource/Training/LastLayerTraining.json Tests/FormulaAudit.json "$tmp/"
swiftc CubeTool/Entity/CubeTransition.swift CubeTool/Training/TrainingCube.swift \
  CubeTool/Training/TrainingLibrary.swift CubeTool/Training/TrainingPlayback.swift CubeTool/Training/TrainingFacelets.swift CubeTool/Training/TrainingMemory.swift CubeTool/Training/TrainingScanState.swift Tests/TrainingRegression.swift -o "$tmp/validate"
"$tmp/validate" "$tmp"

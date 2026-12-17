#!/bin/bash
# 使用 macOS 原生 SceneKit 验证 iOS 共用的节点与贴纸材质。
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp CubeTool/Resource/Training/GANTraining.json "$tmp/"
swiftc CubeTool/Entity/CubeTransition.swift CubeTool/Training/{TrainingCube,TrainingLibrary,TrainingFacelets,TrainingPlayback,TrainingScanState,TrainingScene}.swift Tests/TrainingSceneRegression.swift -o "$tmp/scene"
"$tmp/scene" "$tmp"

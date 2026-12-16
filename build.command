#!/bin/zsh
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR"

export CLANG_MODULE_CACHE_PATH="$DIR/.build/clang-module-cache"
export SWIFTPM_CACHE_PATH="$DIR/.build/swiftpm-cache"

swift build -c release

BUILD_DIR="$(swift build -c release --show-bin-path)"

echo "Built:"
echo "  $BUILD_DIR/CodexTrafficLightApp"
echo "  $BUILD_DIR/codex-light-mxp"
echo "  $BUILD_DIR/codex-light-hook-mxp"

#!/bin/sh
# 앱 패키지의 Swift 단위 테스트. 추가 인자는 swift test에 넘긴다(예: --filter RunTests).
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)

# Command Line Tools만 있는 Mac에서는 swift-testing 매크로 플러그인을 컴파일러가 못 찾아
# "plugin for module 'TestingMacros' not found"로 실패할 때가 있다. Xcode 환경에는 이 폴더가 없을 수 있어 있을 때만 넘긴다.
PLUGIN_DIR=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
if [ -d "$PLUGIN_DIR" ]; then
  set -- -Xswiftc -plugin-path -Xswiftc "$PLUGIN_DIR" "$@"
fi

# 중간 산출물은 저장소 밖에 둔다. 기본 경로로 실행하면 app/.build가 저장소 안에 생긴다.
exec swift test --scratch-path "$HOME/.pmh-build/swiftpm" --package-path "$ROOT/app" "$@"
